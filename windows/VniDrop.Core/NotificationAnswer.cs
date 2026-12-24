namespace VniDrop.Core;

public enum NotificationQuestion
{
    ReceiverRequest,
    SavedDeviceOffer,
    PairingRequest,
}

/// <summary>A button pressed on a notification: which question, and the answer.</summary>
public sealed record NotificationAnswer(NotificationQuestion Question, string Id, bool Accepted)
{
    private const string QuestionKey = "question";
    private const string IdKey = "id";
    private const string AnswerKey = "answer";
    private const string Accept = "accept";
    private const string Decline = "decline";

    public IReadOnlyDictionary<string, string> Arguments => new Dictionary<string, string>
    {
        [QuestionKey] = Question.ToString(),
        [IdKey] = Id,
        [AnswerKey] = Accepted ? Accept : Decline,
    };

    /// <summary>Null when the notification itself was clicked, or its arguments are not an exact answer.</summary>
    public static NotificationAnswer? Parse(IDictionary<string, string> arguments) =>
        arguments.TryGetValue(QuestionKey, out var name)
        && Enum.GetValues<NotificationQuestion>().Cast<NotificationQuestion?>()
            .FirstOrDefault(value => value.ToString() == name) is { } question
        && arguments.TryGetValue(IdKey, out var id) && id.Length > 0
        && arguments.TryGetValue(AnswerKey, out var answer) && answer is Accept or Decline
            ? new(question, id, answer == Accept)
            : null;

    /// <summary>A notification can outlive its question, so the current state decides whether it still counts.</summary>
    public bool IsPending(CoreSnapshot snapshot) => Question switch
    {
        NotificationQuestion.ReceiverRequest => snapshot.Requests.Any(request =>
            request.Value.id == Id && request.Status == ReceiverStatus.Requested),
        NotificationQuestion.SavedDeviceOffer => snapshot.Offers.Any(offer => offer.transferId == Id),
        NotificationQuestion.PairingRequest => snapshot.Relationships.Any(relationship =>
            relationship.remoteEndpointId == Id && relationship.state == Native.DeviceRelationshipState.PendingIncoming),
        _ => throw new ArgumentOutOfRangeException(nameof(Question)),
    };
}
