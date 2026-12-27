using System.Globalization;
using AvaloniaEdit.Document;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Psx.Xmb;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Psx;

/// <summary>File type of the text editor.</summary>
public sealed record SyntaxChoice(string Name, XmbSyntax Syntax)
{
    public string Name { get => T(field); init; } = Name;

    public static IReadOnlyList<SyntaxChoice> All { get; } = [new("XML", XmbSyntax.Xml), new(Mark("Dictionary (DIC)"), XmbSyntax.Dictionary)];

    public override string ToString() => Name;
}

/// <summary>Edits the texts of the menu (XML and DIC files) and translates them.</summary>
public sealed partial class XmbTextTool : ToolViewModel
{
    private static readonly FileType Files = new(Mark("Menu files"), "*.xml", "*.dic"), XmlFiles = new(Mark("XML files"), "*.xml"), DicFiles = new(Mark("DIC files"), "*.dic");
    private XmbTextFile file = new();

    public XmbTextTool()
    {
        Syntax = SyntaxChoice.All[0];
        Document.UndoStack.PropertyChanged += (_, _) => UpdateState();
    }

    public TextDocument Document { get; } = new();

    public IReadOnlyList<SyntaxChoice> Syntaxes => SyntaxChoice.All;

    [ObservableProperty]
    public partial SyntaxChoice Syntax { get; set; }

    [ObservableProperty]
    public partial bool ShowLineNumbers { get; set; } = true;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasFile), nameof(Name))]
    [NotifyCanExecuteChangedFor(nameof(SaveCommand))]
    public partial string? FilePath { get; private set; }

    public bool HasFile => FilePath is not null;

    public string Name => FilePath is null ? T("New file") : Path.GetFileName(FilePath);

    public bool HasChanges => !Document.UndoStack.IsOriginalFile;

    public override bool HasUnsavedChanges => HasChanges;

    public string State => HasChanges ? ListOf([T(file.EncodingName), T("not saved")]) : T(file.EncodingName);

    public override void UseFiles(IReadOnlyList<string> files) => _ = LoadAsync(files[0]);

    [RelayCommand]
    private async Task OpenAsync()
    {
        if (await AppHost.Files.OpenFileAsync(T("Open a file of the menu"), "psx.texts", Files, XmlFiles, DicFiles) is { } path) await LoadAsync(path);
    }

    /// <summary>Opens a file after a question about changes that are not saved.</summary>
    public async Task LoadAsync(string path)
    {
        if (IsBusy) return;
        if (HasChanges && !await AppHost.Dialogs.ConfirmAsync(T("Unsaved changes"), T($"The changes to {Name} are not saved."), T("Discard changes"), dangerous: true)) return;
        try
        {
            file = await Task.Run(() => XmbTextFile.Load(path));
            Result = null;
            Syntax = SyntaxChoice.All.First(s => s.Syntax == XmbStrings.SyntaxOf(path));
            Document.Text = file.Text;
            Document.UndoStack.ClearAll();
            Document.UndoStack.MarkAsOriginalFile();
            FilePath = path;
            UpdateState();
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException) { ShowError(ex); }
    }

    private bool CanSave => HasFile && IsIdle;

    /// <summary>Saves in the encoding the file had. The original stays beside it as .bak.</summary>
    [RelayCommand(CanExecute = nameof(CanSave))]
    private async Task SaveAsync()
    {
        if (await WriteAsync(FilePath!)) AppHost.Toasts.Success(T($"{Name} was saved."));
    }

    [RelayCommand]
    private async Task SaveAsAsync()
    {
        string name = FilePath is null ? Syntax.Syntax == XmbSyntax.Xml ? "menu.xml" : "menu.dic" : Name;
        if (await AppHost.Files.SaveFileAsync(T("Save as"), "psx.texts", name, Syntax.Syntax == XmbSyntax.Xml ? XmlFiles : DicFiles) is { } path && await WriteAsync(path)) FilePath = path;
    }

    /// <summary>Translates all texts with a LibreTranslate server that the user names.</summary>
    [RelayCommand]
    private async Task TranslateAsync()
    {
        string text = Document.Text;
        var syntax = Syntax.Syntax;
        int count = XmbStrings.Find(text, syntax).Count;
        if (count == 0) { Result = new ToolResult(syntax == XmbSyntax.Xml ? T("The file has no texts in the form str=\"...\".") : T("The file has no texts between quotation marks.")) { IsError = true }; return; }
        if (await AppHost.Dialogs.ShowAsync(new TranslateDialog(count) { Title = T("Translate texts") }) is not { } choice) return;
        string? translated = null;
        var result = await RunJobAsync(T($"Translate into {choice.Language.Name}"), async operation =>
        {
            (translated, int done, int skipped) = await new Translator(choice.Service).TranslateAsync(text, syntax, choice.Language.Code, operation).ConfigureAwait(false);
            string? left = skipped == 0 ? null : T(skipped, $"{skipped} text stayed unchanged, because a placeholder such as %s was lost.", $"{skipped} texts stayed unchanged, because a placeholder such as %s was lost.");
            return new ToolResult(Sentences(T(done, $"{done} text was translated into {choice.Language.Name}.", $"{done} texts were translated into {choice.Language.Name}."), left, T("Machines make mistakes: check the texts before you use the file.")));
        });
        if (result is null || translated is null) return;
        // One step, so a single "Undo" brings the old texts back.
        Document.Text = translated;
    }

    private async Task<bool> WriteAsync(string path)
    {
        try
        {
            file.Text = Document.Text.ReplaceLineEndings("\n");
            if (file.FindUnsupported() is { } letter)
            {
                if (!await AppHost.Dialogs.ConfirmAsync(T("Unsupported characters"), T($"The file uses {file.EncodingName}, which does not include the character \"{letter}\". Save it as UTF-8 instead? Try the file on the console before you replace the original."), T("Save as UTF-8"))) return false;
                file.UseUtf8();
                if (file.Text != Document.Text.ReplaceLineEndings("\n")) Document.Text = file.Text;
            }
            byte[] data = file.ToBytes();
            await Task.Run(() => { if (File.Exists(path) && path == FilePath) XmbAsset.Replace(path, data); else OutputFile.WriteAllBytes(path, data); });
            Document.UndoStack.MarkAsOriginalFile();
            UpdateState();
            XmbFiles.NotifyChanged(path);
            return true;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { ShowError(ex); return false; }
    }

    private void UpdateState()
    {
        OnPropertyChanged(nameof(HasChanges));
        OnPropertyChanged(nameof(State));
    }
}

/// <summary>What the user chose for a translation.</summary>
public sealed record TranslateChoice(TranslationLanguage Language, TranslationService Service);

/// <summary>Asks for language and translation server.</summary>
public sealed partial class TranslateDialog : DialogViewModel<TranslateChoice>
{
    private const string AddressKey = "psx.translate.address", ApiKeyKey = "psx.translate.key", LanguageKey = "psx.translate.language", PauseKey = "psx.translate.pause";

    public TranslateDialog(int count)
    {
        Width = 520;
        var values = AppHost.Settings.Values;
        Text = T(count, $"{count} text will be sent to a LibreTranslate server. Use your own server or one you trust.", $"{count} texts will be sent to a LibreTranslate server. Use your own server or one you trust.");
        Address = values.GetValueOrDefault(AddressKey) ?? "";
        ApiKey = values.GetValueOrDefault(ApiKeyKey) ?? "";
        Language = Languages.FirstOrDefault(l => l.Code == values.GetValueOrDefault(LanguageKey)) ?? Languages.First(l => l.Code == "en");
        Pause = decimal.TryParse(values.GetValueOrDefault(PauseKey), NumberStyles.Number, CultureInfo.InvariantCulture, out decimal pause) ? pause : 1;
    }

    public string Text { get; }

    public IReadOnlyList<TranslationLanguage> Languages => Translator.Languages;

    [ObservableProperty]
    public partial TranslationLanguage Language { get; set; }

    [ObservableProperty]
    public partial string Address { get; set; }

    [ObservableProperty]
    public partial string? AddressError { get; private set; }

    [ObservableProperty]
    public partial string ApiKey { get; set; }

    /// <summary>Seconds between two requests. Public servers block faster programs.</summary>
    [ObservableProperty]
    public partial decimal? Pause { get; set; }

    partial void OnAddressChanged(string value) => AddressError = null;

    [RelayCommand]
    private static void OpenProject() => SystemOpen.Url("https://github.com/LibreTranslate/LibreTranslate");

    [RelayCommand]
    private void Start()
    {
        string address = Address.Trim();
        if (!Uri.TryCreate(address, UriKind.Absolute, out var uri) || uri.Scheme is not ("http" or "https")) { AddressError = T("Enter the address of a server, for example http://localhost:5000."); return; }
        decimal pause = Pause ?? 1;
        AppHost.SettingsStore.Update(s =>
        {
            (s.Values[AddressKey], s.Values[ApiKeyKey], s.Values[LanguageKey]) = (address, ApiKey.Trim(), Language.Code);
            s.Values[PauseKey] = pause.ToString(CultureInfo.InvariantCulture);
        });
        Close(new TranslateChoice(Language, new TranslationService(address, ApiKey.Trim(), TimeSpan.FromSeconds((double)pause))));
    }
}
