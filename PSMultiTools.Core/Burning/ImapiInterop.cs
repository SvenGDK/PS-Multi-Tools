using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

namespace PSMultiTools.Core.Burning;

// The burning service of Windows (IMAPI2). The interfaces end after the last member that is used; the order of the members is the order in the type library of imapi2.dll.

[ComImport, Guid("27354130-7F64-5B0F-8F00-5D77AFBE261E"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
internal interface IDiscMaster2
{
    [DispId(-4)] object NewEnum { [return: MarshalAs(UnmanagedType.IUnknown)] get; }
    [DispId(0)] string this[int index] { [return: MarshalAs(UnmanagedType.BStr)] get; }
    [DispId(1)] int Count { get; }
    [DispId(2)] bool IsSupportedEnvironment { [return: MarshalAs(UnmanagedType.VariantBool)] get; }
}

[ComImport, Guid("27354133-7F64-5B0F-8F00-5D77AFBE261E"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
internal interface IDiscRecorder2
{
    [DispId(256)] void EjectMedia();
    [DispId(257)] void CloseTray();
    [DispId(258)] void AcquireExclusiveAccess([MarshalAs(UnmanagedType.VariantBool)] bool force, [MarshalAs(UnmanagedType.BStr)] string clientName);
    [DispId(259)] void ReleaseExclusiveAccess();
    [DispId(260)] void DisableMcn();
    [DispId(261)] void EnableMcn();
    [DispId(262)] void InitializeDiscRecorder([MarshalAs(UnmanagedType.BStr)] string recorderUniqueId);
    [DispId(0)] string ActiveDiscRecorder { [return: MarshalAs(UnmanagedType.BStr)] get; }
    [DispId(513)] string VendorId { [return: MarshalAs(UnmanagedType.BStr)] get; }
    [DispId(514)] string ProductId { [return: MarshalAs(UnmanagedType.BStr)] get; }
    [DispId(515)] string ProductRevision { [return: MarshalAs(UnmanagedType.BStr)] get; }
    [DispId(516)] string VolumeName { [return: MarshalAs(UnmanagedType.BStr)] get; }
    [DispId(517)] object[] VolumePathNames { [return: MarshalAs(UnmanagedType.SafeArray, SafeArraySubType = VarEnum.VT_VARIANT)] get; }
    [DispId(518)] bool DeviceCanLoadMedia { [return: MarshalAs(UnmanagedType.VariantBool)] get; }
    [DispId(519)] int LegacyDeviceNumber { get; }
    [DispId(520)] object[] SupportedFeaturePages { [return: MarshalAs(UnmanagedType.SafeArray, SafeArraySubType = VarEnum.VT_VARIANT)] get; }
    [DispId(521)] object[] CurrentFeaturePages { [return: MarshalAs(UnmanagedType.SafeArray, SafeArraySubType = VarEnum.VT_VARIANT)] get; }
    [DispId(522)] object[] SupportedProfiles { [return: MarshalAs(UnmanagedType.SafeArray, SafeArraySubType = VarEnum.VT_VARIANT)] get; }
    [DispId(523)] object[] CurrentProfiles { [return: MarshalAs(UnmanagedType.SafeArray, SafeArraySubType = VarEnum.VT_VARIANT)] get; }
}

[ComImport, Guid("27354153-9F64-5B0F-8F00-5D77AFBE261E"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
internal interface IDiscFormat2Data
{
    [DispId(2048)] [return: MarshalAs(UnmanagedType.VariantBool)] bool IsRecorderSupported(IDiscRecorder2 recorder);
    [DispId(2049)] [return: MarshalAs(UnmanagedType.VariantBool)] bool IsCurrentMediaSupported(IDiscRecorder2 recorder);
    [DispId(1792)] bool MediaPhysicallyBlank { [return: MarshalAs(UnmanagedType.VariantBool)] get; }
    [DispId(1793)] bool MediaHeuristicallyBlank { [return: MarshalAs(UnmanagedType.VariantBool)] get; }
    [DispId(1794)] object[] SupportedMediaTypes { [return: MarshalAs(UnmanagedType.SafeArray, SafeArraySubType = VarEnum.VT_VARIANT)] get; }
    [DispId(256)] void SetRecorder(IDiscRecorder2 value);
    [DispId(256)] IDiscRecorder2 GetRecorder();
    [DispId(257)] void SetBufferUnderrunFreeDisabled([MarshalAs(UnmanagedType.VariantBool)] bool value);
    [DispId(257)] [return: MarshalAs(UnmanagedType.VariantBool)] bool GetBufferUnderrunFreeDisabled();
    [DispId(260)] void SetPostgapAlreadyInImage([MarshalAs(UnmanagedType.VariantBool)] bool value);
    [DispId(260)] [return: MarshalAs(UnmanagedType.VariantBool)] bool GetPostgapAlreadyInImage();
    [DispId(262)] MediaState CurrentMediaStatus { get; }
    [DispId(263)] int WriteProtectStatus { get; }
    [DispId(264)] int TotalSectorsOnMedia { get; }
    [DispId(265)] int FreeSectorsOnMedia { get; }
    [DispId(266)] int NextWritableAddress { get; }
    [DispId(267)] int StartAddressOfPreviousSession { get; }
    [DispId(268)] int LastWrittenAddressOfPreviousSession { get; }
    [DispId(269)] void SetForceMediaToBeClosed([MarshalAs(UnmanagedType.VariantBool)] bool value);
    [DispId(269)] [return: MarshalAs(UnmanagedType.VariantBool)] bool GetForceMediaToBeClosed();
    [DispId(270)] void SetDisableConsumerDvdCompatibilityMode([MarshalAs(UnmanagedType.VariantBool)] bool value);
    [DispId(270)] [return: MarshalAs(UnmanagedType.VariantBool)] bool GetDisableConsumerDvdCompatibilityMode();
    [DispId(271)] int CurrentPhysicalMediaType { get; }
    [DispId(272)] void SetClientName([MarshalAs(UnmanagedType.BStr)] string value);
    [DispId(272)] [return: MarshalAs(UnmanagedType.BStr)] string GetClientName();
    [DispId(273)] int RequestedWriteSpeed { get; }
    [DispId(274)] bool RequestedRotationTypeIsPureCav { [return: MarshalAs(UnmanagedType.VariantBool)] get; }
    [DispId(275)] int CurrentWriteSpeed { get; }
    [DispId(276)] bool CurrentRotationTypeIsPureCav { [return: MarshalAs(UnmanagedType.VariantBool)] get; }
    [DispId(277)] object[] SupportedWriteSpeeds { [return: MarshalAs(UnmanagedType.SafeArray, SafeArraySubType = VarEnum.VT_VARIANT)] get; }
    [DispId(278)] object[] SupportedWriteSpeedDescriptors { [return: MarshalAs(UnmanagedType.SafeArray, SafeArraySubType = VarEnum.VT_VARIANT)] get; }
    [DispId(279)] void SetForceOverwrite([MarshalAs(UnmanagedType.VariantBool)] bool value);
    [DispId(279)] [return: MarshalAs(UnmanagedType.VariantBool)] bool GetForceOverwrite();
    [DispId(280)] object[] MultisessionInterfaces { [return: MarshalAs(UnmanagedType.SafeArray, SafeArraySubType = VarEnum.VT_VARIANT)] get; }
    [DispId(512)] void Write(IStream data);
    [DispId(513)] void CancelWrite();
    [DispId(514)] void SetWriteSpeed(int requestedSectorsPerSecond, [MarshalAs(UnmanagedType.VariantBool)] bool rotationTypeIsPureCav);
}

[ComImport, Guid("27354156-8F64-5B0F-8F00-5D77AFBE261E"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
internal interface IDiscFormat2Erase
{
    [DispId(2048)] [return: MarshalAs(UnmanagedType.VariantBool)] bool IsRecorderSupported(IDiscRecorder2 recorder);
    [DispId(2049)] [return: MarshalAs(UnmanagedType.VariantBool)] bool IsCurrentMediaSupported(IDiscRecorder2 recorder);
    [DispId(1792)] bool MediaPhysicallyBlank { [return: MarshalAs(UnmanagedType.VariantBool)] get; }
    [DispId(1793)] bool MediaHeuristicallyBlank { [return: MarshalAs(UnmanagedType.VariantBool)] get; }
    [DispId(1794)] object[] SupportedMediaTypes { [return: MarshalAs(UnmanagedType.SafeArray, SafeArraySubType = VarEnum.VT_VARIANT)] get; }
    [DispId(256)] void SetRecorder(IDiscRecorder2 value);
    [DispId(256)] IDiscRecorder2 GetRecorder();
    [DispId(257)] void SetFullErase([MarshalAs(UnmanagedType.VariantBool)] bool value);
    [DispId(257)] [return: MarshalAs(UnmanagedType.VariantBool)] bool GetFullErase();
    [DispId(258)] int CurrentPhysicalMediaType { get; }
    [DispId(259)] void SetClientName([MarshalAs(UnmanagedType.BStr)] string value);
    [DispId(259)] [return: MarshalAs(UnmanagedType.BStr)] string GetClientName();
    [DispId(513)] void EraseMedia();
}

[ComImport, Guid("D2FFD834-958B-426D-8470-2A13879C6A91"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
internal interface IBurnVerification
{
    void SetBurnVerificationLevel(int value);
    int GetBurnVerificationLevel();
}

/// <summary>State of a running burn. It is passed to <see cref="IDataEvents"/>.</summary>
[ComImport, Guid("2735413D-7F64-5B0F-8F00-5D77AFBE261E"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
internal interface IDiscFormat2DataEventArgs
{
    [DispId(256)] int StartLba { get; }
    [DispId(257)] int SectorCount { get; }
    [DispId(258)] int LastReadLba { get; }
    [DispId(259)] int LastWrittenLba { get; }
    [DispId(262)] int TotalSystemBuffer { get; }
    [DispId(263)] int UsedSystemBuffer { get; }
    [DispId(264)] int FreeSystemBuffer { get; }
    [DispId(768)] int ElapsedTime { get; }
    [DispId(769)] int RemainingTime { get; }
    [DispId(770)] int TotalTime { get; }
    [DispId(771)] WriteAction CurrentAction { get; }
}

/// <summary>Events of <see cref="IDiscFormat2Data"/>.</summary>
[ComImport, Guid("2735413C-7F64-5B0F-8F00-5D77AFBE261E"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
internal interface IDataEvents
{
    [DispId(512)] void Update([MarshalAs(UnmanagedType.IDispatch)] object sender, [MarshalAs(UnmanagedType.IDispatch)] object progress);
}

/// <summary>Events of <see cref="IDiscFormat2Erase"/>.</summary>
[ComImport, Guid("2735413A-7F64-5B0F-8F00-5D77AFBE261E"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
internal interface IEraseEvents
{
    [DispId(512)] void Update([MarshalAs(UnmanagedType.IDispatch)] object sender, int elapsedSeconds, int estimatedTotalSeconds);
}

[Flags]
internal enum MediaState
{
    Overwritable = 0x1,
    Blank = 0x2,
    Appendable = 0x4,
    FinalSession = 0x8,
    Damaged = 0x400,
    EraseRequired = 0x800,
    NonEmptySession = 0x1000,
    WriteProtected = 0x2000,
    Finalized = 0x4000,
    Unsupported = 0x8000,
}

internal enum WriteAction
{
    ValidatingMedia,
    FormattingMedia,
    InitializingHardware,
    CalibratingPower,
    WritingData,
    Finalization,
    Completed,
    Verifying,
}

[ComImport, Guid("2735412E-7F64-5B0F-8F00-5D77AFBE261E")]
internal class MsftDiscMaster2;

[ComImport, Guid("2735412D-7F64-5B0F-8F00-5D77AFBE261E")]
internal class MsftDiscRecorder2;

[ComImport, Guid("2735412A-7F64-5B0F-8F00-5D77AFBE261E")]
internal class MsftDiscFormat2Data;

[ComImport, Guid("2735412B-7F64-5B0F-8F00-5D77AFBE261E")]
internal class MsftDiscFormat2Erase;
