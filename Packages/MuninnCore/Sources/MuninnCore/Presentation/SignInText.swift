import Foundation

public enum SignInText {
    /// How long the device code has left, in words that don't change every second.
    public static func expiry(remaining: TimeInterval) -> String {
        if remaining <= 0 { return "The code has expired" }
        if remaining < 60 { return "The code expires in less than a minute" }
        let minutes = Int((remaining / 60).rounded())
        return minutes == 1 ? "The code expires in 1 minute" : "The code expires in \(minutes) minutes"
    }
}
