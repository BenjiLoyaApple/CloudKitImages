import Testing
@testable import CloudKitImages

struct AvatarInitialsTests {
    @Test(arguments: [
        ("Benji Loya", "BL"),
        ("anna maria lee", "AM"),
        ("  Alex  ", "A"),
        ("Alex\tJohnson", "AJ"),
        ("", "")
    ])
    func initialsComeFromTheFirstTwoWords(name: String, expected: String) {
        // Given
        let fullName = name

        // When
        let initials = InitialsView.initials(from: fullName)

        // Then
        #expect(initials == expected)
    }
}
