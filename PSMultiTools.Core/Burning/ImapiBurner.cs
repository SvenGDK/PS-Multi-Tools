using System.Globalization;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Runtime.Versioning;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Burning;

/// <summary>Burns with the service of Windows (IMAPI2). It handles CD, DVD and Blu-ray.</summary>
[SupportedOSPlatform("windows")]
public sealed class ImapiBurner : IDiscBurner
{
    private const string ClientName = "PS Multi Tools";
    private const int VerifyComplete = 2, SecondsToGetReady = 20;
    private const int RequestCancelled = unchecked((int)0xC0AA0002), NoMedia = unchecked((int)0xC0AA0202), BecomingReady = unchecked((int)0xC0AA0205), IsBusy = unchecked((int)0xC0AA0207);

    // The calls block until the drive answers, so they always run on a worker thread.
    public Task<IReadOnlyList<DiscDrive>> ListDrivesAsync(CancellationToken token) => Task.Run(ListDrives, token);

    public async Task<DiscMedia> ReadMediaAsync(DiscDrive drive, CancellationToken token)
    {
        for (int second = 0; ; second++)
        {
            try { return await Task.Run(() => Use(drive, ReadMedia), token).ConfigureAwait(false); }
            catch (UserException ex) when (ex.InnerException is COMException { HResult: NoMedia }) { return DiscMedia.None; }
            // A disc that was just inserted needs some seconds.
            catch (UserException ex) when (second < SecondsToGetReady && ex.InnerException is COMException { HResult: BecomingReady or IsBusy }) { await Task.Delay(1000, token).ConfigureAwait(false); }
        }
    }

    public Task BurnAsync(DiscDrive drive, DiscMedia media, BurnJob job, Operation operation) => Task.Run(() => Use(drive, recorder => Burn(recorder, media, job, operation)), operation.Token);

    public Task EraseAsync(DiscDrive drive, bool complete, Operation operation) => Task.Run(() => Use(drive, recorder => Erase(recorder, complete, operation)), operation.Token);

    public Task EjectAsync(DiscDrive drive, CancellationToken token) => Task.Run(() => Use(drive, recorder => { recorder.EjectMedia(); return true; }), token);

    private static IReadOnlyList<DiscDrive> ListDrives()
    {
        using var objects = new ComObjects();
        try
        {
            var master = objects.Add((IDiscMaster2)new MsftDiscMaster2());
            var drives = new List<DiscDrive>();
            int count = master.Count;
            for (int i = 0; i < count; i++)
            {
                string id = master[i];
                try
                {
                    var recorder = objects.Add((IDiscRecorder2)new MsftDiscRecorder2());
                    recorder.InitializeDiscRecorder(id);
                    string letter = recorder.VolumePathNames.OfType<string>().FirstOrDefault()?.TrimEnd('\\') ?? "", name = $"{recorder.VendorId.Trim()} {recorder.ProductId.Trim()}".Trim();
                    drives.Add(new DiscDrive(id, letter.Length > 0 ? $"{letter}  {name}" : name));
                }
                // A drive that another program uses must not hide the others.
                catch (COMException ex) { App.AppLog.Error($"The drive {id} does not answer", ex); }
            }
            return drives;
        }
        catch (COMException ex) { throw Explain(ex); }
    }

    /// <summary>Opens a drive, runs an action and frees everything.</summary>
    private static T Use<T>(DiscDrive drive, Func<IDiscRecorder2, T> action)
    {
        using var objects = new ComObjects();
        try
        {
            var recorder = objects.Add((IDiscRecorder2)new MsftDiscRecorder2());
            recorder.InitializeDiscRecorder(drive.Id);
            return action(recorder);
        }
        catch (COMException ex) { throw Explain(ex); }
    }

    private static DiscMedia ReadMedia(IDiscRecorder2 recorder)
    {
        using var objects = new ComObjects();
        var format = objects.Add((IDiscFormat2Data)new MsftDiscFormat2Data());
        if (!format.IsCurrentMediaSupported(recorder))
        {
            // Closed discs and pressed discs end here. The profile still tells what it is.
            string profile = recorder.CurrentProfiles.Select(p => NameOfProfile(Convert.ToInt32(p, CultureInfo.InvariantCulture))).FirstOrDefault(p => p.Length > 0) ?? "";
            return profile.Length == 0 ? DiscMedia.None : new DiscMedia { IsPresent = true, Type = profile, Problem = T($"This {profile} disc cannot be written.") };
        }

        format.SetRecorder(recorder);
        string type = MediaTypes.NameOf(format.CurrentPhysicalMediaType);
        var state = format.CurrentMediaStatus;
        bool isRewritable = MediaTypes.IsRewritable(type);
        long capacity = Size(() => format.TotalSectorsOnMedia), free = Size(() => format.FreeSectorsOnMedia);
        return new DiscMedia
        {
            IsPresent = true, Type = type, IsRewritable = isRewritable, Capacity = capacity, Free = free,
            IsBlank = state.HasFlag(MediaState.Blank) || format.MediaHeuristicallyBlank,
            Speeds = [.. format.SupportedWriteSpeeds.Select(s => Convert.ToInt32(s, CultureInfo.InvariantCulture)).Where(s => s > 0).Distinct().OrderDescending()
                .Select(s => MediaTypes.Speed(type, (double)s / Math.Max(1, MediaTypes.SingleSpeed(type)), s.ToString(CultureInfo.InvariantCulture)))],
            Problem = state.HasFlag(MediaState.WriteProtected) ? T("The disc is write-protected.") : state.HasFlag(MediaState.Damaged) ? T("The disc is damaged.") : state.HasFlag(MediaState.Unsupported) ? T($"This {type} disc cannot be written.") : null,
        };

        // Without a size the burning service checks it when the burn starts.
        static long Size(Func<int> sectors)
        {
            try { return (long)sectors() * MediaTypes.SectorSize; }
            catch (COMException ex) when (ex.HResult is not (NoMedia or BecomingReady or IsBusy)) { return 0; }
        }
    }

    private static bool Burn(IDiscRecorder2 recorder, DiscMedia media, BurnJob job, Operation operation)
    {
        using var objects = new ComObjects();
        var format = Open(recorder, objects);
        if (!media.IsBlank && !format.CurrentMediaStatus.HasFlag(MediaState.Overwritable))
        {
            // CD-RW and DVD-RW discs have to be erased before they are written again. All others are overwritten directly.
            Erase(recorder, complete: false, operation);
            format = Open(recorder, objects);
        }
        format.SetForceOverwrite(!media.IsBlank);
        format.SetForceMediaToBeClosed(job.Close && !media.IsRewritable);
        ((IBurnVerification)format).SetBurnVerificationLevel(job.Verify ? VerifyComplete : 0);
        if (int.TryParse(job.Speed.Value, NumberStyles.None, CultureInfo.InvariantCulture, out int speed)) format.SetWriteSpeed(speed, rotationTypeIsPureCav: false);

        Marshal.ThrowExceptionForHR(SHCreateStreamOnFileEx(Path.GetFullPath(job.Image), ShareDenyWrite, 0, false, null, out var image));
        objects.Add(image);
        operation.ThrowIfCancelled();
        var events = new DataEvents(operation, job.Verify);
        using (new KeepAwake())
        using (new EventConnection(format, typeof(IDataEvents).GUID, events, objects))
        {
            try { format.Write(image); }
            catch (COMException ex) when (events.IsStopped || ex.HResult == RequestCancelled) { throw new OperationCanceledException(operation.Token); }
        }
        if (events.IsStopped) throw new OperationCanceledException(operation.Token);
        try { if (job.Eject) recorder.EjectMedia(); }
        // The disc is complete, also when it stays in the drive.
        catch (COMException ex) { operation.Log(T($"The drive does not open. {Explain(ex).Message}")); }
        return true;
    }

    private static IDiscFormat2Data Open(IDiscRecorder2 recorder, ComObjects objects)
    {
        var format = objects.Add((IDiscFormat2Data)new MsftDiscFormat2Data());
        format.SetRecorder(recorder);
        format.SetClientName(ClientName);
        return format;
    }

    private static bool Erase(IDiscRecorder2 recorder, bool complete, Operation operation)
    {
        using var objects = new ComObjects();
        var format = objects.Add((IDiscFormat2Erase)new MsftDiscFormat2Erase());
        if (!format.IsCurrentMediaSupported(recorder)) throw new UserException(T("This disc cannot be erased. Only rewritable discs can, for example BD-RE, DVD-RW and CD-RW."));
        format.SetRecorder(recorder);
        format.SetClientName(ClientName);
        format.SetFullErase(complete);
        operation.Begin(T("Erasing the disc"));
        using (new KeepAwake())
        using (new EventConnection(format, typeof(IEraseEvents).GUID, new EraseEvents(operation), objects)) format.EraseMedia();
        return true;
    }

    /// <summary>Texts for errors a user can do something about. All others show the text of Windows.</summary>
    internal static UserException Explain(COMException error)
    {
        string text = unchecked((uint)error.HResult) switch
        {
            0x80040154 => T("The Windows burning service (IMAPI2) is not installed on this computer."),
            0xC0AA0007 => T("The disc was written, but checking it found errors. Burn another disc at a lower speed."),
            0xC0AA0202 => T("There is no disc in the drive."),
            0xC0AA0203 or 0xC0AA0406 => T("The drive cannot write this kind of disc."),
            0xC0AA0204 => T("The disc is upside down."),
            0xC0AA0205 or 0xC0AA0206 or 0xC0AA0207 => T("The drive is still busy with the disc. Try again in a moment."),
            0xC0AA0209 => T("The disc is write-protected."),
            0xC0AA0210 or 0x80AA0900 => T("Another program is using the drive. Close it and try again."),
            0xC0AA020F => T("The drive does not support the speed of this disc."),
            0xC0AA0300 => T("The drive did not get the data fast enough. Burn at a lower speed and copy the image to an internal drive first."),
            0xC0AA0402 => T("The disc is not in a state in which it can be written. Insert an empty disc."),
            0xC0AA0403 => T("Windows cannot burn this image. Its size has to be a multiple of 2048 bytes."),
            0xC0AA0404 => T("The image is too large for the disc."),
            0xC0AA0405 => T("The disc is not empty."),
            0x80AA0904 => T("This disc cannot be erased."),
            _ => T($"The drive reports an error: {error.Message.Trim()} (0x{error.HResult:X8})"),
        };
        return new UserException(text, error);
    }

    /// <summary>Names of the profiles of the MMC standard, for discs the burning service does not accept.</summary>
    internal static string NameOfProfile(int profile) => profile switch
    {
        0x08 => "CD-ROM",
        0x09 => "CD-R",
        0x0A => "CD-RW",
        0x10 => "DVD-ROM",
        0x11 => "DVD-R",
        0x12 => "DVD-RAM",
        0x13 or 0x14 => "DVD-RW",
        0x15 or 0x16 => "DVD-R DL",
        0x1A => "DVD+RW",
        0x1B => "DVD+R",
        0x2A => "DVD+RW DL",
        0x2B => "DVD+R DL",
        0x40 => "BD-ROM",
        0x41 or 0x42 => "BD-R",
        0x43 => "BD-RE",
        0x50 => "HD DVD-ROM",
        0x51 => "HD DVD-R",
        0x52 => "HD DVD-RAM",
        _ => "",
    };

    private const uint ShareDenyWrite = 0x20;

    [DllImport("shlwapi.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int SHCreateStreamOnFileEx(string file, uint mode, uint attributes, [MarshalAs(UnmanagedType.Bool)] bool create, IStream? template, out IStream stream);

    [DllImport("kernel32.dll")]
    private static extern uint SetThreadExecutionState(uint state);

    /// <summary>Keeps the computer awake. A disc is lost when it goes to sleep during a burn.</summary>
    private sealed class KeepAwake : IDisposable
    {
        private const uint Continuous = 0x80000000, SystemRequired = 1;

        public KeepAwake() => SetThreadExecutionState(Continuous | SystemRequired);

        public void Dispose() => SetThreadExecutionState(Continuous);
    }

    /// <summary>Frees COM objects in reverse order.</summary>
    internal sealed class ComObjects : IDisposable
    {
        private readonly Stack<object> objects = new();

        public T Add<T>(T value) where T : class
        {
            objects.Push(value);
            return value;
        }

        public void Dispose()
        {
            // The events count as users of the same object, so releasing it once would keep the drive in use.
            while (objects.TryPop(out object? value)) Marshal.FinalReleaseComObject(value);
        }
    }

    /// <summary>Connects an object with its event interface as long as it lives.</summary>
    internal sealed class EventConnection : IDisposable
    {
        private readonly IConnectionPoint point;
        private readonly int cookie;

        public EventConnection(object source, Guid events, object listener, ComObjects objects)
        {
            ((IConnectionPointContainer)source).FindConnectionPoint(ref events, out var found);
            point = objects.Add(found!);
            point.Advise(listener, out cookie);
        }

        public void Dispose() => point.Unadvise(cookie);
    }

    [ComVisible(true), ClassInterface(ClassInterfaceType.None)]
    internal sealed class DataEvents : IDataEvents
    {
        private readonly Operation operation, writing, checking;
        private WriteAction last = (WriteAction)(-1);

        public DataEvents(Operation operation, bool isVerified)
        {
            this.operation = operation;
            // Checking takes about as long as writing.
            (writing, checking) = isVerified ? (operation.Part(0, 0.5), operation.Part(0.5, 1)) : (operation, operation);
        }

        /// <summary>True when the service has accepted to stop the burn.</summary>
        public bool IsStopped { get; private set; }

        /// <summary>Called by the burning service several times per second. An exception must not leave this method.</summary>
        public void Update(object sender, object progress)
        {
            if (IsStopped) return;
            if (operation.Token.IsCancellationRequested)
            {
                // A burn can only be stopped from inside of its event. While nothing is written yet this is refused, then the next event tries again.
                try { ((IDiscFormat2Data)sender).CancelWrite(); IsStopped = true; }
                catch (COMException) { }
                return;
            }
            var burn = (IDiscFormat2DataEventArgs)progress;
            try { Show(burn.CurrentAction, burn.StartLba, burn.SectorCount, burn.LastWrittenLba, burn.LastReadLba, burn.RemainingTime); }
            catch (OperationCanceledException) { /* The next event stops the burn. */ }
        }

        internal void Show(WriteAction action, long start, long count, long written, long read, int remainingSeconds)
        {
            switch (action)
            {
                case WriteAction.WritingData when count > 0:
                    writing.Report(Math.Clamp(written - start, 0, count), count, remainingSeconds > 0 ? T($"Writing, {ByteSize.FormatTime(TimeSpan.FromSeconds(remainingSeconds))} left") : T("Writing"));
                    break;
                case WriteAction.Verifying when count > 0 && read > start:
                    checking.Report(Math.Min(read - start, count), count, T("Checking the disc"));
                    break;
                case var other when other != last:
                    operation.Begin(TextOf(other));
                    break;
            }
            last = action;
        }

        private static string TextOf(WriteAction action) => action switch
        {
            WriteAction.ValidatingMedia => T("Reading the disc"),
            WriteAction.FormattingMedia => T("Formatting the disc"),
            WriteAction.InitializingHardware => T("Preparing the drive"),
            WriteAction.CalibratingPower => T("Adjusting the laser"),
            WriteAction.WritingData => T("Writing"),
            WriteAction.Finalization => T("Closing the disc"),
            WriteAction.Verifying => T("Checking the disc"),
            _ => T("Finishing"),
        };
    }

    [ComVisible(true), ClassInterface(ClassInterfaceType.None)]
    internal sealed class EraseEvents(Operation operation) : IEraseEvents
    {
        public void Update(object sender, int elapsedSeconds, int estimatedTotalSeconds)
        {
            // Erasing cannot be cancelled, the drive always finishes it.
            if (operation.Token.IsCancellationRequested || estimatedTotalSeconds <= 0) return;
            operation.Report(Math.Min(elapsedSeconds, estimatedTotalSeconds), estimatedTotalSeconds, T("Erasing the disc"));
        }
    }
}
