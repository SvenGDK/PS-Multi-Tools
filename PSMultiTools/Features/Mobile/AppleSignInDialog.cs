using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Mobile.Apple;
using PSMultiTools.Dialogs;

namespace PSMultiTools.Features.Mobile;

/// <summary>Signs in with an Apple Account: first the password, then the code of the second factor. The result is the session, or null when the user closes the dialog.</summary>
public sealed partial class AppleSignInDialog(ComputerIdentity computer) : DialogViewModel<AppleSession>
{
    private readonly CancellationTokenSource cancel = new();
    private TaskCompletionSource<CodeAnswer?>? question;

    [ObservableProperty]
    public partial string Email { get; set; } = "";

    [ObservableProperty]
    public partial string Password { get; set; } = "";

    [ObservableProperty]
    public partial string Code { get; set; } = "";

    [ObservableProperty]
    public partial string? Error { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsIdle))]
    public partial bool IsWorking { get; private set; }

    public bool IsIdle => !IsWorking;

    /// <summary>Null while the dialog shows the fields for email and password.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsPasswordStep), nameof(IsCodeStep), nameof(IsPhoneStep), nameof(CodeText), nameof(Phones), nameof(CanSendText))]
    public partial CodeRequest? Request { get; private set; }

    public bool IsPasswordStep => Request is null;

    public bool IsPhoneStep => Request?.Phones.Count > 0;

    public bool IsCodeStep => Request is not null && !IsPhoneStep;

    /// <summary>A code on the other devices can also come as text message.</summary>
    public bool CanSendText => IsCodeStep && Request?.SentTo is null;

    public IReadOnlyList<TrustedPhone> Phones => Request?.Phones ?? [];

    public string CodeText => Request?.SentTo switch
    {
        null => T("Tap \"Allow\" on your other Apple device and enter the code that it shows."),
        // Apple does not always tell the number.
        { Number: "" } => T("Enter the code from the text message."),
        var phone => T($"Enter the code from the text message to {phone.Number}."),
    };

    [RelayCommand]
    private async Task SignInAsync()
    {
        if (string.IsNullOrWhiteSpace(Email) || Password.Length == 0)
        {
            Error = T("Enter the email address and the password.");
            return;
        }
        (Error, IsWorking) = (null, true);
        try
        {
            using var account = new AppleAccount(computer);
            var session = await Task.Run(() => account.SignInAsync(Email, Password, AskForCodeAsync, new Operation(token: cancel.Token)));
            Password = "";
            Close(session);
        }
        catch (OperationCanceledException) { /* The user has closed the dialog. */ }
        catch (Exception ex)
        {
            AppLog.Error("Sign-in with an Apple Account", ex);
            (Request, Error) = (null, UserException.Describe(ex));
        }
        finally { IsWorking = false; }
    }

    internal async Task<CodeAnswer?> AskForCodeAsync(CodeRequest request)
    {
        var answer = await Dispatcher.UIThread.InvokeAsync(() =>
        {
            question = new(TaskCreationOptions.RunContinuationsAsynchronously);
            (Request, Error, Code, IsWorking) = (request, request.Problem, "", false);
            return question;
        });
        return await answer.Task;
    }

    private void Answer(CodeAnswer? answer)
    {
        (Error, IsWorking) = (null, true);
        question?.TrySetResult(answer);
    }

    [RelayCommand]
    private void Confirm()
    {
        if (string.IsNullOrWhiteSpace(Code)) Error = T("Enter the code.");
        else Answer(new CodeAnswer(Code));
    }

    [RelayCommand]
    private void SendText() => Answer(new CodeAnswer(null));

    [RelayCommand]
    private void ChoosePhone(TrustedPhone phone) => Answer(new CodeAnswer(null, phone));

    public override void Dismiss()
    {
        cancel.Cancel();
        question?.TrySetResult(null);
        base.Dismiss();
    }
}
