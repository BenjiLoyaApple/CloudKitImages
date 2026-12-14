import Foundation
import Testing
@testable import CloudKitImages

struct LocalizationTests {
    @Test(arguments: [
        ("ru", "Remove Photo", "Удалить фото"),
        ("ru", "Choose Another Photo", "Выбрать другое фото"),
        ("ar", "Remove Photo", "إزالة الصورة"),
        ("ru", "The image couldn't be loaded.", "Не удалось загрузить изображение."),
        ("ar", "The image couldn't be loaded.", "تعذّر تحميل الصورة.")
    ])
    func packageShipsItsOwnTranslations(language: String, key: String, expected: String) throws {
        // Given
        let path = try #require(Bundle.module.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))

        // When
        let translation = bundle.localizedString(forKey: key, value: nil, table: nil)

        // Then
        #expect(translation == expected)
    }
}
