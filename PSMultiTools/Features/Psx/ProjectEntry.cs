using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Library;
using PSMultiTools.Core.Psx;
using PSMultiTools.Core.Psx.Drives;
using PSMultiTools.Core.Psx.Projects;

namespace PSMultiTools.Features.Psx;

/// <summary>A project in the list.</summary>
public sealed partial class ProjectEntry : ObservableObject
{
    private const int CoverWidth = 200;

    private ProjectEntry(PsxProject project) => Project = project;

    public PsxProject Project { get; }

    public string Name => Project.Name;

    public override string ToString() => Name;

    /// <summary>Title in the menu of the console.</summary>
    public string Title { get; private init; } = "";

    public string Subtitle => $"{Project.KindName}{(Project.Id.Length > 0 ? $", {Project.Id}" : "")}";

    public Bitmap? Cover { get; private init; }

    /// <summary>Shown when there is no cover.</summary>
    public string Initials => Project.Kind switch { PsxProjectKind.Homebrew => "APP", PsxProjectKind.Ps1Game => "PS1", _ => "PS2" };

    public bool HasCover => Cover is not null;

    public bool IsPrepared { get; private init; }

    /// <summary>Name of the partition on the connected drive, or null.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(State), nameof(IsInstalled), nameof(IsUsable))]
    public partial string? Partition { get; private set; }

    public bool IsInstalled => Partition is not null;

    /// <summary>Only a part of the project is on the drive, for example after an interrupted installation.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(State), nameof(IsUsable))]
    public partial bool IsIncomplete { get; private set; }

    /// <summary>The installed project is complete.</summary>
    public bool IsUsable => IsInstalled && !IsIncomplete;

    public string State => IsIncomplete ? T("Incomplete on the drive") : IsInstalled ? T("On the drive") : IsPrepared ? T("Prepared") : T("Not prepared");

    /// <summary>Files and values for the details.</summary>
    public IReadOnlyList<DetailRow> Details { get; private init; } = [];

    /// <summary>What is missing, or null.</summary>
    public string? Problem { get; private init; }

    public bool HasProblem => Problem is not null;

    /// <summary>Reads title and cover from the project folder. Runs on a worker thread.</summary>
    public static ProjectEntry Create(PsxProject project)
    {
        string title = "";
        Bitmap? cover = null;
        try
        {
            string icon = project.PathOf("icon.sys"), picture = project.PathOf("res", "jkt_001.png");
            if (File.Exists(icon)) title = IconSys.Parse(File.ReadAllBytes(icon)).Title;
            if (File.Exists(picture))
            {
                using var stream = File.OpenRead(picture);
                cover = Bitmap.DecodeToWidth(stream, CoverWidth, BitmapInterpolationMode.HighQuality);
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException or InvalidOperationException or NullReferenceException) { AppLog.Error($"Details of {project.File}", ex); }

        var rows = new List<DetailRow>();
        if (title.Length > 0 && title != project.Name) rows.Add(new DetailRow(T("Title"), title));
        rows.Add(new DetailRow(project.Kind == PsxProjectKind.Homebrew ? T("Program") : project.Kind == PsxProjectKind.Ps1Game ? T("Disc") : T("Disc image"), project.Source));
        for (int i = 0; i < project.MoreDiscs.Count; i++) rows.Add(new DetailRow(T($"Disc {i + 2}"), project.MoreDiscs[i]));
        rows.Add(new DetailRow(T("Folder"), project.Folder));
        if (Directory.Exists(project.Folder)) rows.Add(new DetailRow(T("Size"), ByteSize.Format(SizeOf(project))));
        return new ProjectEntry(project)
        {
            Title = title,
            Cover = cover,
            IsPrepared = ProjectPreparer.IsPrepared(project),
            Details = rows,
            Problem = !Directory.Exists(project.Folder) ? T("The project folder does not exist. Edit and save the project to create it again.")
                : project.Kind == PsxProjectKind.Ps2Game && !File.Exists(project.Source) ? T("The disc image was moved or deleted. Choose it again before you install the game.") : null,
        };
    }

    /// <summary>Looks for the project on the connected drive.</summary>
    public void Update(ApaTable? table)
    {
        var found = table is null ? null : PsxInstaller.FindInstalled(Project, Title.Length > 0 ? Title : Project.Name, table);
        IsIncomplete = found is not null && !PsxInstaller.IsComplete(found);
        Partition = found?.Name;
    }

    /// <summary>The project folder, with the disc image of a PS2 game.</summary>
    private static long SizeOf(PsxProject project)
    {
        try
        {
            long size = FolderTree.Files(project.Folder).Sum(f => f.Size);
            return project.Kind == PsxProjectKind.Ps2Game && File.Exists(project.Source) ? size + ByteSize.OfFile(project.Source) : size;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return 0; }
    }
}
