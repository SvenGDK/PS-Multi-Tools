using System.Text;
using Avalonia.Threading;
using AvaloniaEdit.Document;
using CommunityToolkit.Mvvm.ComponentModel;

namespace PSMultiTools.Controls;

/// <summary>Collects log lines from any thread and shows them in blocks, so fast programs do not slow down the window.</summary>
public sealed partial class LogBuffer : ObservableObject
{
    private const int MaxLines = 20_000;
    private readonly Lock gate = new();
    private readonly StringBuilder pending = new();
    private bool scheduled;

    public TextDocument Document { get; } = new();

    [ObservableProperty]
    public partial bool HasText { get; private set; }

    /// <summary>Raised on the UI thread after new text was added.</summary>
    public event Action? Appended;

    public void Add(string line)
    {
        lock (gate)
        {
            pending.Append(line).Append('\n');
            if (scheduled) return;
            scheduled = true;
        }
        Dispatcher.UIThread.Post(Flush, DispatcherPriority.Background);
    }

    public void Clear()
    {
        lock (gate) pending.Clear();
        Document.Text = "";
        HasText = false;
    }

    private void Flush()
    {
        string text;
        lock (gate) { text = pending.ToString(); pending.Clear(); scheduled = false; }
        if (text.Length == 0) return;
        Document.BeginUpdate();
        Document.Insert(Document.TextLength, text);
        if (Document.LineCount > MaxLines) Document.Remove(0, Document.GetLineByNumber(Document.LineCount - (MaxLines / 2)).Offset);
        Document.EndUpdate();
        Document.UndoStack.ClearAll();
        HasText = true;
        Appended?.Invoke();
    }
}
