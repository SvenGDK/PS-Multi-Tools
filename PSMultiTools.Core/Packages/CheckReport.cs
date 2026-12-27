namespace PSMultiTools.Core.Packages;

/// <summary>How a check has ended.</summary>
public enum CheckState
{
    Right,
    Warning,
    Wrong,

    /// <summary>Nothing tells whether it is right.</summary>
    Unknown,
}

/// <summary>One line of a report.</summary>
/// <param name="Name">What was checked, for example a part of a package or a file.</param>
public sealed record CheckLine(CheckState State, string Name, string Text);

/// <summary>What a check has found.</summary>
/// <param name="State">The state of everything together.</param>
/// <param name="Summary">The answer in one or two sentences.</param>
public sealed record CheckReport(CheckState State, string Summary, IReadOnlyList<CheckLine> Lines);
