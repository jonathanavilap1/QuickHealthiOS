import Foundation

enum AppConfig {
    static let apiBaseURL = URL(string: "https://pdrlraqfx6.execute-api.us-east-1.amazonaws.com")!

    static let cognitoRegion = "us-east-1"
    static let cognitoClientId = "4uimkuog2viip5jkqg72urarig"

    static var cognitoAuthURL: URL {
        URL(string: "https://cognito-idp.\(cognitoRegion).amazonaws.com/")!
    }
}
