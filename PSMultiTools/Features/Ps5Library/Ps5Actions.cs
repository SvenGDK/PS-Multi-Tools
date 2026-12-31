using System.Globalization;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Library;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Packages;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Dialogs;
using PSMultiTools.Features.Shared;
using PSMultiTools.Library;
using PSMultiTools.Services;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Library;

/// <summary>Everything that can be done with an entry of the PS5 library.</summary>
internal sealed partial class Ps5Actions(Ps5LibraryViewModel library)
{
    private const string PatternKey = "ps5.library.pattern";
    private static readonly FileType Pictures = new(Mark("Pictures"), "*.png", "*.jpg", "*.jpeg", "*.webp", "*.bmp", "*.gif", "*.dds");
    private static readonly FileType Sounds = new(Mark("ATRAC9 sound"), "*.at9");

    public IReadOnlyList<LibraryAction> Create(LibraryEntry entry, Ps5Item item) => item.Source switch
    {
        Ps5Source.Folder => ForFolder(item),
        Ps5Source.Package => ForPackage(item),
        _ => ForConsole(item),
    };

    private List<LibraryAction> ForFolder(Ps5Item item)
    {
        var actions = new List<LibraryAction>
        {
            new(T("Upload to console"), "Icon.Upload", ChooseUploadAsync) { IsPrimary = true },
            new(T("Open folder"), "Icon.FolderOpen", _ => { SystemOpen.Reveal(item.Path); return Task.CompletedTask; }) { IsButton = true },
            Ps5LibraryViewModel.Copy(),
        };
        AddLink(actions, Ps5Links.Updates(item));
        AddEditors(actions, item);
        AddChanges(actions, item);
        actions.Add(new LibraryAction(T("Rename folder"), "Icon.TextCursorInput", RenameAsync));
        bool isFirst = true;
        foreach (var link in Ps5Links.ForFolder(item)) isFirst &= !AddLink(actions, link, startsGroup: isFirst);
        if (AppHost.Tools.Find("ps5.bps") is not null && Ps5Links.Libraries(item) is { Count: > 0 } libraries)
            actions.Add(LibraryAction.Menu(T("Patch a library"), "Icon.Puzzle", [.. libraries.Select(Open)]));
        AddTexts(actions, item);
        return actions;
    }

    private List<LibraryAction> ForPackage(Ps5Item item)
    {
        var actions = new List<LibraryAction>();
        AddLink(actions, Ps5Links.Details(item), isPrimary: true);
        actions.Add(new LibraryAction(T("Open folder"), "Icon.FolderOpen", _ => { SystemOpen.Reveal(item.Path); return Task.CompletedTask; }) { IsButton = true });
        actions.Add(Ps5LibraryViewModel.Copy(entry => ((Ps5Item)entry.Item).Parts is { Count: > 0 } parts ? parts : [entry.Item.Path]));
        foreach (var link in Ps5Links.ForPackage(item)) AddLink(actions, link);
        AddLink(actions, Ps5Links.Updates(item));
        if (item.Param is not null) actions.Add(new LibraryAction(T("Show param.json"), "Icon.FileBraces", _ => { Edit("ps5.param", new JsonPackageSource(item.Path)); return Task.CompletedTask; }));
        actions.Add(new LibraryAction(T("Rename file"), "Icon.TextCursorInput", RenameAsync) { StartsGroup = true });
        AddTexts(actions, item);
        return actions;
    }

    private List<LibraryAction> ForConsole(Ps5Item item)
    {
        var actions = new List<LibraryAction>();
        if (item.Param is not null) actions.Add(new LibraryAction(T("Start on the console"), "Icon.Play", StartAsync) { IsPrimary = true });
        // Homebrew is started by its script, which only runs in the page of websrv.
        else if (item.Group == Ps5Item.Homebrew) actions.Add(new LibraryAction(T("Open websrv"), "Icon.Globe", OpenWebSrvAsync) { IsPrimary = true });
        if (item.IsInstalled == true) actions.Add(new LibraryAction(T("Start installed title"), "Icon.CirclePlay", LaunchAsync));
        actions.Add(new LibraryAction(T("Copy to computer"), "Icon.Download", DownloadAsync) { IsButton = true });
        actions.Add(LibraryAction.Menu(T("Move to"), "Icon.FolderOutput",
            [.. Ps5Storage.All.Where(s => s != Ps5Storage.Of(item.Path))
                .Select(s => new LibraryAction(s.Name, IconOf(s), entry => MoveAsync(entry, s)) { StartsGroup = s.Root is "/mnt/usb0" or "/mnt/ext0" })]));
        actions.Add(new LibraryAction(T("Calculate size"), "Icon.Hash", MeasureAsync));
        AddLink(actions, Ps5Links.Updates(item));
        AddEditors(actions, item);
        AddChanges(actions, item);
        AddTexts(actions, item);
        actions.Add(new LibraryAction(T("Copy path"), "Icon.Clipboard", async _ => { if (await SystemClipboard.SetTextAsync(item.Path)) AppHost.Toasts.Info(T($"{item.Path} was copied.")); }));
        actions.Add(new LibraryAction(T("Delete from the console"), "Icon.Trash", DeleteAsync) { StartsGroup = true });
        return actions;
    }

    // --- Parts of the menus ---

    private static string IconOf(Ps5Storage storage) => storage.Root == "/data" ? "Icon.HardDrive" : storage.Root.StartsWith("/mnt/usb", StringComparison.Ordinal) ? "Icon.Usb" : "Icon.MemoryStick";

    private static void AddEditors(List<LibraryAction> actions, Ps5Item item)
    {
        if (item.Param is not null) actions.Add(new LibraryAction(T("Edit param.json"), "Icon.FileBraces", _ => EditAsync("ps5.param", item, "sce_sys/param.json")) { StartsGroup = true });
        if (item.HasManifest) actions.Add(new LibraryAction(T("Edit manifest.json"), "Icon.FileBraces", _ => EditAsync("ps5.manifest", item, "manifest.json")));
    }

    private void AddChanges(List<LibraryAction> actions, Ps5Item item)
    {
        if (item.Param is not { } param) return;
        string current = param.Category?.ToString(CultureInfo.InvariantCulture) ?? "";
        actions.Add(LibraryAction.Menu(T("Change"), "Icon.Pencil",
            new LibraryAction(T("Title"), "Icon.Type", ChangeTitleAsync),
            new LibraryAction(T("Versions"), "Icon.Tag", ChangeVersionsAsync),
            new LibraryAction(T("Icon"), "Icon.Image", ChangeIconAsync) { StartsGroup = true },
            new LibraryAction(T("Background"), "Icon.Images", ChangeBackgroundAsync),
            new LibraryAction(T("Music"), "Icon.FileMusic", ChangeMusicAsync)));
        actions.Add(LibraryAction.Menu(T("Change type"), "Icon.Tags",
            [.. JsonFileType.Param.Key("applicationCategoryType")!.Choices.Select(c => new LibraryAction(c.Label, c.Json == current ? "Icon.Check" : "", entry => ChangeTypeAsync(entry, c)))]));
    }

    private static void AddTexts(List<LibraryAction> actions, Ps5Item item)
    {
        bool isFirst = true;
        foreach (var (label, text) in new[] { (T("Copy title ID"), item.Id), (T("Copy content ID"), item.ContentId) })
        {
            if (text.Length == 0) continue;
            actions.Add(new LibraryAction(label, "Icon.Clipboard", async _ => { if (await SystemClipboard.SetTextAsync(text)) AppHost.Toasts.Info(T($"{text} was copied.")); }) { StartsGroup = isFirst });
            isFirst = false;
        }
        if (item.UpdateAddress.Length > 0) actions.Add(new LibraryAction(T("Open update address"), "Icon.ExternalLink", _ => { SystemOpen.Url(item.UpdateAddress); return Task.CompletedTask; }));
    }

    private static bool AddLink(List<LibraryAction> actions, Ps5Link? link, bool isPrimary = false, bool startsGroup = false)
    {
        if (link is null || AppHost.Tools.Find(link.ToolId) is null) return false;
        actions.Add(Open(link) with { IsPrimary = isPrimary, StartsGroup = startsGroup });
        return true;
    }

    private static LibraryAction Open(Ps5Link link) => new(link.Label, link.Icon, _ => { AppHost.Navigator.OpenTool(link.ToolId, link.Files); return Task.CompletedTask; });

    // --- Editors ---

    private static async Task EditAsync(string tool, Ps5Item item, string name)
    {
        if (!item.IsRemote) { Edit(tool, new JsonFileSource(Path.Combine([item.Path, .. name.Split('/')]))); return; }
        if (await ConsoleAddressPrompt.RequireAsync(ConsoleId.PS5) is { } address) Edit(tool, new JsonConsoleSource(address, RemotePath.Combine(item.Path, name)));
    }

    private static void Edit(string tool, JsonSource source) => AppHost.Navigator.OpenTool(tool, page => _ = ((JsonEditorTool)page).OpenAsync(source));

    // --- Copies ---

    /// <summary>Asks for the drive and the folder name. The last drive is suggested.</summary>
    private static async Task ChooseUploadAsync(LibraryEntry entry)
    {
        const string Key = "ps5.library.storage";
        string last = AppHost.Settings.Values.GetValueOrDefault(Key) ?? "";
        var storage = new ChoiceField(T("Drive", "storage drive of the PS5"), Ps5Storage.All.Select(s => new Choice(s.Name, s))) { Help = T("Backups go into the homebrew folder of the drive. Files that exist there are replaced.") };
        storage.Select(Ps5Storage.All.FirstOrDefault(s => s.Root == last));
        var folder = new TextField(T("Folder name"))
        {
            Text = Path.GetFileName(entry.Item.Path), IsRequired = true,
            Validate = t => t.AsSpan().ContainsAny('/', '\\') || t is "." or ".." ? T("The name cannot contain / or \\.") : null,
        };
        if (await ConsoleAddressPrompt.RequireAsync(ConsoleId.PS5) is null
            || !await AppHost.Dialogs.ShowAsync(new FieldDialog(storage, folder) { Title = T($"Upload {entry.Title}"), ConfirmLabel = T("Upload") })) return;
        var chosen = storage.ValueAs<Ps5Storage>();
        AppHost.SettingsStore.Update(s => s.Values[Key] = chosen.Root);
        Upload(entry, RemotePath.Combine(chosen.Folder, folder.Value));
    }

    private static void Upload(LibraryEntry entry, string target)
    {
        var address = AppHost.Settings.Ps5;
        string source = entry.Item.Path;
        var activity = new ActivityItem { Title = T($"Upload {entry.Title}"), Icon = "Icon.Upload", Detail = $"{address.Host}: {target}", Retry = () => Upload(entry, target) };
        _ = AppHost.Activity.RunAsync(activity, async operation =>
        {
            await using var ftp = await Ps5Console.ConnectAsync(address, operation.Token);
            await ftp.UploadFolderAsync(source, target, operation);
            return null;
        });
    }

    private static async Task DownloadAsync(LibraryEntry entry)
    {
        if (await AppHost.Files.OpenFolderAsync(T("Copy to folder"), "copy") is { } folder) await DownloadToAsync(entry, folder);
    }

    internal static async Task DownloadToAsync(LibraryEntry entry, string folder)
    {
        if (await ConsoleAddressPrompt.RequireAsync(ConsoleId.PS5) is null) return;
        string target = Path.Combine(folder, FileNames.Clean(RemotePath.NameOf(entry.Item.Path)));
        bool isContinued = false;
        if (Directory.Exists(target) || File.Exists(target))
            switch (await AppHost.Dialogs.ChooseAsync(T("Folder already exists"),
                T($"{Path.GetFileName(target)} is already in {folder}. \"Continue\" copies only files that are missing or have a different size, for example after an interruption."),
                new("cancel", T("Cancel")), new("both", T("Keep both")), new("continue", T("Continue")), new("replace", T("Replace"), IsPrimary: true)))
            {
                case "both": target = FileNames.MakeUnique(target); break;
                case "continue": isContinued = true; break;
                case "replace": break;
                default: return;
            }
        Download(entry, target, isContinued);
    }

    /// <param name="isContinued">Leaves out files that are complete. A retry after an error always does that.</param>
    private static void Download(LibraryEntry entry, string target, bool isContinued)
    {
        var address = AppHost.Settings.Ps5;
        string source = entry.Item.Path;
        var activity = new ActivityItem { Title = T($"Copy {entry.Title}"), Icon = "Icon.Download", Detail = target, Retry = () => Download(entry, target, isContinued: true) };
        _ = AppHost.Activity.RunAsync(activity, async operation =>
        {
            await using var ftp = await Ps5Console.ConnectAsync(address, operation.Token);
            await ftp.DownloadFolderAsync(source, target, operation, skipComplete: isContinued);
            return target;
        });
    }

    // --- Actions on the console ---

    private static async Task StartAsync(LibraryEntry entry)
    {
        if (await ConsoleAddressPrompt.RequireAsync(ConsoleId.PS5) is not { } address) return;
        var item = (Ps5Item)entry.Item;
        if (item.Id.Length == 0) { await AppHost.Dialogs.MessageAsync(T("Start on the console"), T("The param.json of this backup has no title ID.")); return; }
        bool isMissing = false;
        bool isDone = await RunQuietlyAsync(T("Start on the console", "name of a running job"), new ActivityItem { Title = T($"Starting {entry.Title}"), Icon = "Icon.Play", Detail = $"{address.Host}: {item.Path}" }, async operation =>
        {
            operation.Begin(T("Looking for dump_runner.elf"));
            string? runner;
            await using (var ftp = await Ps5Console.ConnectAsync(address, operation.Token)) runner = await Ps5Console.FindDumpRunnerAsync(ftp, item.Path, operation.Token);
            if (isMissing = runner is null) return;
            operation.Begin(T("Starting"));
            await Ps5WebSrv.StartAsync(address.Host, Ps5WebSrv.Port, runner!, item.Path, [item.Id], operation.Token);
        });
        if (isDone && isMissing) await OfferDumpRunnerAsync(entry, address);
        else if (isDone) AppHost.Toasts.Success(T($"{entry.Title} is starting on the console."));
    }

    /// <summary>Backups are started by the program dump_runner.elf, which has to be on the console.</summary>
    private static async Task OfferDumpRunnerAsync(LibraryEntry entry, ConsoleAddress address)
    {
        string target = $"{Ps5Storage.All[0].Folder}/dump_runner.elf";
        string? answer = await AppHost.Dialogs.ChooseAsync(T("dump_runner.elf is missing"),
            T($"The console needs dump_runner.elf to start backups. \"Dump Runner\" is on the Downloads tab. Extract it and choose dump_runner.elf here. It will then be copied to {target}."),
            new("cancel", T("Cancel")), new("choose", T("Choose file"), IsPrimary: true));
        if (answer == "choose" && await AppHost.Files.OpenFileAsync("dump_runner.elf", "ps5.dump_runner", new FileType("dump_runner.elf", "*.elf")) is { } file)
            await InstallDumpRunnerAsync(entry, address, file, target);
    }

    internal static async Task InstallDumpRunnerAsync(LibraryEntry entry, ConsoleAddress address, string file, string target)
    {
        bool isDone = await AppHost.Activity.RunAsync(new ActivityItem { Title = T("Upload dump_runner.elf"), Icon = "Icon.Upload", Detail = $"{address.Host}: {target}" }, async operation =>
        {
            await using var ftp = await Ps5Console.ConnectAsync(address, operation.Token);
            await ftp.UploadFileAsync(file, target, operation);
            return null;
        });
        if (isDone) await StartAsync(entry);
    }

    private static async Task LaunchAsync(LibraryEntry entry)
    {
        if (await ConsoleAddressPrompt.RequireAsync(ConsoleId.PS5) is not { } address) return;
        try
        {
            await Ps5WebSrv.LaunchAsync(address.Host, Ps5WebSrv.Port, entry.Item.Id, CancellationToken.None);
            AppHost.Toasts.Success(T($"{entry.Title} is starting on the console."));
        }
        catch (UserException ex) { await AppHost.Dialogs.ErrorAsync(T("Start on the console"), ex); }
    }

    private static async Task OpenWebSrvAsync(LibraryEntry entry)
    {
        if (await ConsoleAddressPrompt.RequireAsync(ConsoleId.PS5) is not { } address) return;
        if (await PayloadSender.IsOpenAsync(address.Host, Ps5WebSrv.Port, TimeSpan.FromSeconds(4), CancellationToken.None)) SystemOpen.Url($"http://{address.Host}:{Ps5WebSrv.Port}/");
        else await AppHost.Dialogs.MessageAsync(T("Open websrv"), T($"websrv does not answer at {address.Host}:{Ps5WebSrv.Port}. Send the websrv payload to the PS5 first."));
    }

    private async Task MoveAsync(LibraryEntry entry, Ps5Storage storage)
    {
        if (await ConsoleAddressPrompt.RequireAsync(ConsoleId.PS5) is not { } address) return;
        var item = (Ps5Item)entry.Item;
        string source = item.Path, target = RemotePath.Combine(storage.Folder, RemotePath.NameOf(source));
        if (!await AppHost.Dialogs.ConfirmAsync(T("Move to another drive"),
            T($"{source} will be moved to {target}. All data goes through this computer, so it takes as long as a download and an upload. The original will be deleted when the copy is complete."),
            T("Move"), dangerous: true)) return;
        bool isDone = await AppHost.Activity.RunAsync(new ActivityItem { Title = T($"Move {entry.Title}"), Icon = "Icon.FolderOutput", Detail = $"{address.Host}: {target}" }, async operation =>
        {
            await using var ftp = await Ps5Console.ConnectAsync(address, operation.Token);
            await Ps5Console.MoveAsync(ftp, source, target, operation);
            return null;
        });
        if (!isDone) return;
        item.Path = target;
        library.ShowChanges(entry);
    }

    private async Task MeasureAsync(LibraryEntry entry)
    {
        if (await ConsoleAddressPrompt.RequireAsync(ConsoleId.PS5) is not { } address) return;
        var item = (Ps5Item)entry.Item;
        (int Files, long Size) result = default;
        if (!await RunQuietlyAsync(T("Calculate size", "name of a running job"), new ActivityItem { Title = T($"Size of {entry.Title}"), Icon = "Icon.Hash", Detail = $"{address.Host}: {item.Path}" }, async operation =>
        {
            await using var ftp = await Ps5Console.ConnectAsync(address, operation.Token);
            result = await Ps5Console.MeasureAsync(ftp, item.Path, operation);
        })) return;
        item.Size = result.Size;
        library.ShowChanges(entry);
        AppHost.Toasts.Info(Titled(entry.Title, ListOf([Counts.Files(result.Files), ByteSize.Format(result.Size)])));
    }

    private async Task DeleteAsync(LibraryEntry entry)
    {
        if (await ConsoleAddressPrompt.RequireAsync(ConsoleId.PS5) is not { } address) return;
        string path = entry.Item.Path;
        if (!await AppHost.Dialogs.ConfirmAsync(T("Delete from the console"), T($"The folder {path} with all its files will be deleted from the console. This cannot be undone."), T("Delete"), dangerous: true)) return;
        if (await AppHost.Activity.RunAsync(new ActivityItem { Title = T($"Delete {entry.Title}"), Icon = "Icon.Trash", Detail = $"{address.Host}: {path}" }, async operation =>
        {
            await using var ftp = await Ps5Console.ConnectAsync(address, operation.Token);
            await ftp.DeleteFolderAsync(path, operation);
            return null;
        })) library.Remove(entry);
    }

    // --- Changes ---

    private async Task ChangeTitleAsync(LibraryEntry entry)
    {
        var root = ((Ps5Item)entry.Item).Param!.Root;
        string language = root.Text("localizedParameters", JsonRegions.DefaultLanguage);
        int count = root.Find("localizedParameters") is JsonObject titles ? titles.Count(t => t.Value is JsonObject) : 0;
        var title = new TextField(T("Title")) { Text = entry.Title, IsRequired = true, Help = count > 1 ? T(count, $"Applies to {count} language of the file.", $"Applies to all {count} languages of the file.") : null };
        var standard = new ChoiceField(T("Default language"), JsonRegions.Languages.OrderBy(l => l.Name, StringComparer.CurrentCultureIgnoreCase).Select(l => new Choice(l.ToString(), l.Code)));
        standard.Select(language.Length > 0 ? language : "en-US");
        if (!await AppHost.Dialogs.ShowAsync(new FieldDialog(title, standard) { Title = T("Change title") })) return;
        await EditParamAsync(entry, r => Ps5BackupEditor.SetTitle(r, title.Value, standard.ValueAs<string>()));
    }

    private Task ChangeTypeAsync(LibraryEntry entry, JsonChoice type) => EditParamAsync(entry, r => r.Put(["applicationCategoryType"], JsonNode.Parse(type.Json)));

    private async Task ChangeVersionsAsync(LibraryEntry entry)
    {
        var root = ((Ps5Item)entry.Item).Param!.Root;
        // Values that every application has cannot be removed here.
        TextField Field(string label, string key, Func<string, string?> check, string? help = null, bool isFixed = false)
            => new(label) { Text = Short(root.Text(key).Trim()), IsCode = true, IsRequired = isFixed && root.Has(key), Validate = check, Help = help };
        static string? Firmware(string text) => JsonRules.ToFirmware(text) is null ? T("Use a version such as 04.51 or 0x0451000000000000.") : null;
        // "04.51" is easier to read than 0x0451000000000000. Values that have no short form stay as they are.
        static string Short(string value) => Ps5ParamInfo.FirmwareText(value) is { Length: > 0 } text && JsonRules.ToFirmware(text) == value ? text : value;
        var content = Field(T("Content version"), "contentVersion", JsonRules.Version, isFixed: true);
        var master = Field(T("Master version"), "masterVersion", JsonRules.MasterVersion, isFixed: true);
        var firmware = Field(T("Required firmware"), "requiredSystemSoftwareVersion", Firmware, T("For example 04.51. Empty: any firmware."));
        var sdk = Field(T("SDK version"), "sdkVersion", Firmware);
        if (!await AppHost.Dialogs.ShowAsync(new FieldDialog(content, master, firmware, sdk) { Title = T("Change versions") })) return;
        await EditParamAsync(entry, r =>
        {
            (string Key, string Value)[] values =
            [
                ("contentVersion", content.Value), ("masterVersion", master.Value),
                ("requiredSystemSoftwareVersion", JsonRules.ToFirmware(firmware.Value) ?? ""), ("sdkVersion", JsonRules.ToFirmware(sdk.Value) ?? ""),
            ];
            foreach (var (key, value) in values)
                if (value.Length == 0) r.Take(key);
                else if (r.Text(key).Trim() != value) r.Put([key], value);
        });
    }

    private async Task EditParamAsync(LibraryEntry entry, Action<JsonObject> change)
    {
        var item = (Ps5Item)entry.Item;
        byte[]? data = null;
        if (!await ChangeAsync(entry, T("Change param.json"), async (files, operation) => data = await Ps5BackupEditor.EditParamAsync(files, change, operation.Token))) return;
        Ps5Scanner.Reload(item, data!);
        library.ShowChanges(entry);
        AppHost.Toasts.Success(T("param.json was saved."));
    }

    private async Task ChangeIconAsync(LibraryEntry entry)
    {
        if (await PickAsync(T("New icon"), "ps5.pictures", Pictures) is { } picture) await SetIconAsync(entry, picture);
    }

    internal async Task SetIconAsync(LibraryEntry entry, byte[] picture)
    {
        byte[]? icon = null;
        if (!await ChangeAsync(entry, T("Change icon"), async (files, operation) => icon = await Ps5BackupEditor.ReplaceIconAsync(files, picture, operation))) return;
        entry.Item.Cover = Ps5Pictures.Icon(icon);
        library.ShowChanges(entry);
        AppHost.Toasts.Success(T("The icon was changed."));
    }

    private async Task ChangeBackgroundAsync(LibraryEntry entry)
    {
        if (await PickAsync(T("New background"), "ps5.pictures", Pictures) is { } picture) await SetBackgroundAsync(entry, picture);
    }

    internal async Task SetBackgroundAsync(LibraryEntry entry, byte[] picture)
    {
        byte[]? background = null;
        if (!await ChangeAsync(entry, T("Change background"), async (files, operation) => background = await Ps5BackupEditor.ReplaceBackgroundAsync(files, picture, operation))) return;
        byte[]? small = await Task.Run(() => Ps5Pictures.Backdrop(background));
        entry.Item.LoadBackground = _ => Task.FromResult(small);
        library.ShowChanges(entry);
        library.Select(entry);
        AppHost.Toasts.Success(T("The background was changed."));
    }

    private async Task ChangeMusicAsync(LibraryEntry entry)
    {
        if (await PickAsync(T("New music"), "ps5.sounds", Sounds) is { } sound) await SetMusicAsync(entry, sound);
    }

    internal async Task SetMusicAsync(LibraryEntry entry, byte[] sound)
    {
        // The player keeps the old file open.
        await StopMusicAsync();
        if (!await ChangeAsync(entry, T("Change music"), (files, operation) => Ps5BackupEditor.ReplaceSoundAsync(files, sound, operation.Token))) return;
        string copy = await Task.Run(() => Ps5Scanner.KeepSound(sound));
        entry.Item.LoadSound = _ => Task.FromResult<string?>(copy);
        library.ShowChanges(entry);
        AppHost.Toasts.Success(T("The music was changed."));
    }

    /// <summary>Works on the files of a backup, on the computer or on the console. Errors are shown in a dialog.</summary>
    private static async Task<bool> ChangeAsync(LibraryEntry entry, string title, Func<Ps5Files, Operation, Task> work)
    {
        var item = (Ps5Item)entry.Item;
        ConsoleAddress? address = null;
        if (item.IsRemote && (address = await ConsoleAddressPrompt.RequireAsync(ConsoleId.PS5)) is null) return false;
        return await RunQuietlyAsync(title, new ActivityItem { Title = Titled(title, entry.Title), Icon = "Icon.Pencil", Detail = item.Path }, async operation =>
        {
            if (address is null) { await work(Ps5Files.On(item.Path), operation); return; }
            await using var ftp = await Ps5Console.ConnectAsync(address, operation.Token);
            await work(Ps5Files.On(ftp, item.Path), operation);
        });
    }

    /// <summary>Runs a short job without a message at the end. An error is shown in a dialog, because the user is waiting for the result.</summary>
    private static async Task<bool> RunQuietlyAsync(string title, ActivityItem activity, Func<Operation, Task> work)
    {
        if (await AppHost.Activity.RunAsync(activity, async operation => { await work(operation); return null; }, notify: false)) return true;
        if (activity.IsFailed) await AppHost.Dialogs.MessageAsync(title, activity.Status);
        return false;
    }

    private static async Task<byte[]?> PickAsync(string title, string key, FileType type)
        => await AppHost.Files.OpenFileAsync(title, key, type) is { } file ? await File.ReadAllBytesAsync(file) : null;

    // --- Names ---

    /// <summary>Renames this backup or all visible ones by a pattern.</summary>
    private async Task RenameAsync(LibraryEntry entry)
    {
        var all = library.Visible.Where(e => e.Item is Ps5Item { IsRemote: false }).ToList();
        var pattern = new TextField(T("Pattern"))
        {
            Text = AppHost.Settings.Values.GetValueOrDefault(PatternKey) ?? Ps5Names.DefaultPattern, IsRequired = true,
            Validate = Ps5Names.Check, Help = T($"Placeholders: {Ps5Names.Placeholders}"),
        };
        var chooser = new ChoiceField(T("Rename"), [new Choice(T("This backup"), false), new Choice(T($"All {all.Count} visible"), true)]) { AsButtons = true, IsVisible = all.Count > 1 };
        var preview = new InfoField(T("New names"));
        IReadOnlyList<LibraryEntry> Chosen() => chooser.ValueAs<bool>() ? all : [entry];
        void ShowNames()
        {
            if (Ps5Names.Check(pattern.Value) is not null) { preview.Text = ""; return; }
            string names = string.Join('\n', Chosen().Take(6).Select(e => Ps5Names.Create(pattern.Value, (Ps5Item)e.Item)));
            preview.Text = Chosen().Count > 6 ? T($"{names}\nand {Chosen().Count - 6} more") : names;
        }

        pattern.Changed += _ => ShowNames();
        chooser.Changed += _ => ShowNames();
        ShowNames();
        if (!await AppHost.Dialogs.ShowAsync(new FieldDialog(pattern, chooser, preview) { Title = T("Rename by pattern"), ConfirmLabel = T("Rename"), Width = 560 })) return;
        AppHost.SettingsStore.Update(s => s.Values[PatternKey] = pattern.Value);
        await StopMusicAsync();

        int done = 0;
        var problems = new List<string>();
        foreach (var each in Chosen().ToList())
        {
            try { if (await RenameAsync(each, Ps5Names.Create(pattern.Value, (Ps5Item)each.Item))) done++; }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException) { problems.Add($"{each.Item.Path}\n  {UserException.Describe(ex)}"); }
        }
        if (problems.Count > 0) await AppHost.Dialogs.MessageAsync(T("Not everything was renamed"), T($"{done} renamed, {problems.Count} not renamed."), string.Join("\n\n", problems));
        else AppHost.Toasts.Success(T(done, $"{done} backup was renamed.", $"{done} backups were renamed."));
    }

    private async Task<bool> RenameAsync(LibraryEntry entry, string name)
    {
        var item = (Ps5Item)entry.Item;
        string before = Path.TrimEndingDirectorySeparator(item.Path), after = Path.Combine(Path.GetDirectoryName(before)!, name);
        if (before == after) return false;
        // Reading the folder for its size would keep it open.
        await library.StopMeasuringAsync(entry);
        try
        {
            if (item.Parts.Count > 0) item.Parts = await Task.Run(() => RenameParts(item.Parts, after));
            else await Task.Run(() => Rename(before, after));
            item.Path = item.Parts.Count > 0 ? item.Parts[0] : after;
            library.ReplaceFolder(before, after);
        }
        finally { library.Measure(entry); }
        library.ShowChanges(entry);
        return true;
    }

    /// <summary>"Game_0.pkg", "Game_sc.pkg" keep the endings that connect them. The first of only two files is "Game.pkg".</summary>
    internal static IReadOnlyList<string> RenameParts(IReadOnlyList<string> parts, string target)
    {
        string stem = Path.ChangeExtension(target, null);
        var names = parts.Select(p => (Old: p, New: stem + PartEnding().Match(p).Value)).ToList();
        if (names.Find(n => n.Old != n.New && File.Exists(n.New)) is { New: { } taken }) throw new UserException(T($"{Path.GetFileName(taken)} already exists."));
        int done = 0;
        try { for (; done < names.Count; done++) File.Move(names[done].Old, names[done].New); }
        catch
        {
            // Parts with different names would not belong together any more.
            while (--done >= 0) File.Move(names[done].New, names[done].Old);
            throw;
        }
        return [.. names.Select(n => n.New)];
    }

    internal static void Rename(string before, string after)
    {
        bool isSame = before.Equals(after, StringComparison.OrdinalIgnoreCase);
        if (!isSame && (Directory.Exists(after) || File.Exists(after))) throw new UserException(T($"{Path.GetFileName(after)} already exists."));
        for (int attempt = 1; ; attempt++)
        {
            try
            {
                if (Directory.Exists(before)) Directory.Move(before, after);
                else File.Move(before, after);
                return;
            }
            // A virus scanner or the Explorer may look at the files for a moment.
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException && attempt < 5) { Thread.Sleep(200 * attempt); }
        }
    }

    private static async Task StopMusicAsync()
    {
        if (!AppHost.Sound.IsPlaying) return;
        AppHost.Sound.Stop();
        await Task.Delay(300);
    }

    [GeneratedRegex(@"(_(\d+|sc))?\.pkg$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex PartEnding();
}
