using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Tools;

/// <summary>A card with fields.</summary>
public sealed partial class FormSection(string? title, IReadOnlyList<Field> fields) : ObservableObject
{
    public string? Title { get; } = title;
    public bool HasTitle => Title is not null;
    public IReadOnlyList<Field> Fields { get; } = fields;

    [ObservableProperty]
    public partial bool IsVisible { get; set; } = true;
}

/// <summary>
/// A tool that is a form: fields, one start button, progress and result. Subclasses define the fields and the work,
/// the page is drawn by FormToolView.
/// </summary>
public abstract partial class FormTool : ToolViewModel
{
    public ObservableCollection<FormSection> Sections { get; } = [];

    /// <summary>Text of the start button, a verb such as "Convert".</summary>
    [ObservableProperty]
    public partial string RunLabel { get; protected set; } = T("Start");

    /// <summary>Text below the title of the progress panel while the job runs.</summary>
    protected virtual string JobTitle => Info.Title;

    protected FormSection AddSection(string? title, params Field[] fields)
    {
        var section = new FormSection(title, fields);
        Sections.Add(section);
        return section;
    }

    /// <summary>Checks that go beyond single fields. Return an error text or null. Runs on the UI thread and may ask questions.</summary>
    protected virtual Task<string?> ValidateAsync() => Task.FromResult<string?>(null);

    /// <summary>The work, on a worker thread. Values of the fields must be read in <see cref="ValidateAsync"/> or here, never changed.</summary>
    protected abstract Task<ToolResult?> ExecuteAsync(Operation operation);

    [RelayCommand]
    private async Task RunAsync()
    {
        if (IsBusy) return;
        Result = null;
        bool valid = true;
        foreach (var section in Sections)
            foreach (var field in section.Fields)
            {
                bool shown = section.IsVisible && field.IsVisible && field.IsEnabled;
                field.Error = shown ? field.Check() : null;
                valid &= field.Error is null;
            }
        if (!valid) return;

        try
        {
            if (await ValidateAsync() is { } problem)
            {
                // An empty text means that the user stopped in a question.
                if (problem.Length > 0) Result = new ToolResult(problem) { IsError = true };
                return;
            }
        }
        catch (Exception ex) { ShowError(ex); return; }
        await RunJobAsync(JobTitle, ExecuteAsync);
    }
}
