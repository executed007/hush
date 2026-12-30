/// What, if anything, hides the chats.
public enum Cover: Equatable {
    case none, lock, checking, warning([String]), offline
}
