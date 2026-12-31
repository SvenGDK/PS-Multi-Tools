namespace PSMultiTools.Core.Common;

/// <summary>An error whose message is written for the user and can be shown as it is.</summary>
public sealed class UserException : Exception
{
    public UserException(string message) : base(message) { }

    public UserException(string message, Exception? inner) : base(message, inner) { }

    /// <summary>Text for the user: the own message of a <see cref="UserException"/>, a readable text for common system errors.</summary>
    public static string Describe(Exception error) => error switch
    {
        UserException => error.Message,
        AggregateException { InnerExceptions: [var single] } => Describe(single),
        FileNotFoundException file => file.FileName is { Length: > 0 } name ? T($"The file {name} does not exist.") : T("A file does not exist."),
        DirectoryNotFoundException => T("The folder does not exist."),
        UnauthorizedAccessException => T("Access denied. Check the write protection and your permissions for this file or folder."),
        EndOfStreamException => T("The file ends too early. It is damaged or incomplete."),
        // Every exception knows the name of the library that has thrown it.
        InvalidDataException or ArgumentException or InvalidOperationException or NotSupportedException when error.Source == LibraryTexts.Context => FromLibrary(error.Message),
        InvalidDataException => error.Message,
        IOException io when IsDiskFull(io) => T("The drive is full."),
        IOException io when IsInUse(io) => T("The file is in use by another program."),
        HttpRequestException { StatusCode: { } code } => T($"The server answered with error {(int)code}."),
        HttpRequestException => T("The server cannot be reached. Check the internet connection."),
        System.Net.Sockets.SocketException => T("No connection. Check the IP address, the port and that the service is running."),
        TimeoutException => T("No answer in time."),
        _ => error.Message,
    };

    /// <summary>Tells where a JSON or XML file is damaged, "" when it is not known. .NET itself only explains such errors in English.</summary>
    public static string PlaceOf(Exception error) => error switch
    {
        System.Text.Json.JsonException { LineNumber: { } line } => T($"Check line {line + 1}."),
        System.Xml.XmlException { LineNumber: > 0 } xml => T($"Check line {xml.LineNumber}."),
        _ => "",
    };

    private static bool IsDiskFull(IOException error) => (error.HResult & 0xFFFF) is 0x70 or 0x27 || error.HResult == 28;

    private static bool IsInUse(IOException error) => OperatingSystem.IsWindows() && (error.HResult & 0xFFFF) is 0x20 or 0x21;
}
