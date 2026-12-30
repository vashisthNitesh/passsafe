import XCTest
import Foundation
@testable import PassSafeCore

final class PassSafeTests: XCTestCase {
    private let fastTestIterations: UInt32 = 100_000

    func testEnvelopeRoundTripWithRichEntries() throws {
        let entry = VaultEntry(
            title: "GitHub 🔐",
            username: "nitesh@example.com",
            password: "Str0ng!Pass#2026_日本語",
            url: "https://www.github.com/login",
            category: .developer,
            notes: "Recovery codes stored offline.",
            isFavorite: true,
            customFields: [
                CustomField(label: "API Token", value: "ghp_secret_12345", isSecret: true),
                CustomField(label: "Org", value: "PassSafe", isSecret: false)
            ]
        )
        let payload = VaultPayload(entries: [entry])
        let (envelope, dek) = try VaultCrypto.createEnvelope(
            payload: payload,
            masterPassword: "Correct-Horse-Battery-Staple-99",
            iterations: fastTestIterations
        )

        let raw = envelope.serialize()
        let parsed = try VaultEnvelope.parse(from: raw)
        let (openedPayload, openedDEK) = try VaultCrypto.openEnvelope(
            parsed,
            masterPassword: "Correct-Horse-Battery-Staple-99"
        )

        XCTAssertEqual(openedDEK, dek)
        XCTAssertEqual(openedPayload.entries.count, 1)
        XCTAssertEqual(openedPayload.entries[0].title, "GitHub 🔐")
        XCTAssertEqual(openedPayload.entries[0].password, "Str0ng!Pass#2026_日本語")
        XCTAssertEqual(openedPayload.entries[0].customFields.count, 2)
        XCTAssertEqual(openedPayload.entries[0].displayHost, "github.com")
    }

    func testWrongMasterPasswordIsRejected() throws {
        let payload = VaultPayload(entries: [VaultEntry(title: "Bank", password: "secret-password-123")])
        let (envelope, _) = try VaultCrypto.createEnvelope(
            payload: payload,
            masterPassword: "MyRealMasterPassword!",
            iterations: fastTestIterations
        )

        XCTAssertThrowsError(
            try VaultCrypto.openEnvelope(envelope, masterPassword: "WrongMasterPassword!")
        )
    }

    func testTamperingWithAnyByteFailsAuthentication() throws {
        let payload = VaultPayload(entries: [VaultEntry(title: "Email", password: "top-secret-password")])
        let (envelope, dek) = try VaultCrypto.createEnvelope(
            payload: payload,
            masterPassword: "MasterPassword#2026",
            iterations: fastTestIterations
        )
        let raw = envelope.serialize()

        // Flip a byte in the salt (offset 20..52)
        var saltTampered = raw
        saltTampered[25] ^= 0xFF
        let parsedSalt = try VaultEnvelope.parse(from: saltTampered)
        XCTAssertThrowsError(try VaultCrypto.openEnvelope(parsedSalt, masterPassword: "MasterPassword#2026"))

        // Flip a byte in the wrapped DEK
        var dekTampered = raw
        dekTampered[60] ^= 0x01
        let parsedDEK = try VaultEnvelope.parse(from: dekTampered)
        XCTAssertThrowsError(try VaultCrypto.openEnvelope(parsedDEK, masterPassword: "MasterPassword#2026"))

        // Flip a byte in the encrypted payload
        var payloadTampered = raw
        payloadTampered[payloadTampered.count - 1] ^= 0x01
        let parsedPayload = try VaultEnvelope.parse(from: payloadTampered)
        XCTAssertThrowsError(try VaultCrypto.decryptPayload(from: parsedPayload, dek: dek))

        // Attempt KDF iteration downgrade (header AAD must reject!)
        var iterTampered = raw
        iterTampered[12] = 0x00
        iterTampered[13] = 0x01
        iterTampered[14] = 0x86
        iterTampered[15] = 0xA1 // 100_001
        let parsedIter = try VaultEnvelope.parse(from: iterTampered)
        XCTAssertThrowsError(try VaultCrypto.openEnvelope(parsedIter, masterPassword: "MasterPassword#2026"))
    }

    func testInvalidMagicRejected() {
        let garbage = Data("NOT_A_VAULT_FILE_1234567890".utf8)
        XCTAssertThrowsError(try VaultEnvelope.parse(from: garbage))
    }

    func testUpdatePayloadAndRewrapMasterPassword() throws {
        let entry1 = VaultEntry(title: "One", password: "Password!111111")
        let entry2 = VaultEntry(title: "Two", password: "Password!222222")

        let (env1, dek) = try VaultCrypto.createEnvelope(
            payload: VaultPayload(entries: [entry1]),
            masterPassword: "OldMasterPassword!",
            iterations: fastTestIterations
        )

        let env2 = try VaultCrypto.updatePayload(
            in: env1,
            payload: VaultPayload(entries: [entry1, entry2]),
            dek: dek
        )
        XCTAssertEqual(env2.wrappedDEK, env1.wrappedDEK)

        let env3 = try VaultCrypto.rewrapEnvelope(
            payload: VaultPayload(entries: [entry1, entry2]),
            dek: dek,
            newMasterPassword: "NewMasterPassword!2027",
            iterations: fastTestIterations
        )
        XCTAssertNotEqual(env3.salt, env1.salt)

        XCTAssertThrowsError(try VaultCrypto.openEnvelope(env3, masterPassword: "OldMasterPassword!"))
        let (opened, _) = try VaultCrypto.openEnvelope(env3, masterPassword: "NewMasterPassword!2027")
        XCTAssertEqual(opened.entries.count, 2)
    }

    func testSecureZeroAndConstantTimeEqual() {
        var bytes: [UInt8] = [1, 2, 3, 4, 5]
        VaultCrypto.secureZero(&bytes)
        XCTAssertTrue(bytes.isEmpty)

        var data = Data([0xAA, 0xBB, 0xCC])
        VaultCrypto.secureZero(&data)
        XCTAssertTrue(data.isEmpty)

        XCTAssertTrue(VaultCrypto.constantTimeEqual(Data([1, 2, 3]), Data([1, 2, 3])))
        XCTAssertFalse(VaultCrypto.constantTimeEqual(Data([1, 2, 3]), Data([1, 2, 4])))
        XCTAssertFalse(VaultCrypto.constantTimeEqual(Data([1, 2]), Data([1, 2, 3])))
    }

    func testVaultStoragePermissionsAndAtomicPersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PassSafeTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storage = VaultStorage(directoryURL: tempDir)
        let (env, _) = try VaultCrypto.createEnvelope(
            payload: VaultPayload(entries: [VaultEntry(title: "Test", password: "Strong!Password123")]),
            masterPassword: "MasterPassword123!",
            iterations: fastTestIterations
        )
        try storage.saveEnvelope(env)

        let dirAttrs = try FileManager.default.attributesOfItem(atPath: tempDir.path)
        let fileAttrs = try FileManager.default.attributesOfItem(atPath: storage.vaultFileURL.path)
        XCTAssertEqual((dirAttrs[.posixPermissions] as? NSNumber)?.intValue, 0o700)
        XCTAssertEqual((fileAttrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)

        let loaded = try storage.loadEnvelope()
        XCTAssertEqual(loaded.serialize(), env.serialize())
    }

    func testPasswordGeneratorOptionsAndStrength() {
        var opts = PasswordGeneratorOptions()
        opts.length = 28
        opts.excludeAmbiguous = true
        let pwd = PasswordGenerator.generate(options: opts)
        XCTAssertEqual(pwd.count, 28)
        XCTAssertFalse(pwd.contains("0"))
        XCTAssertFalse(pwd.contains("O"))
        XCTAssertFalse(pwd.contains("1"))
        XCTAssertFalse(pwd.contains("l"))
        XCTAssertFalse(pwd.contains("I"))
        XCTAssertGreaterThanOrEqual(PasswordGenerator.assessStrength(of: pwd), .strong)

        var phraseOpts = PasswordGeneratorOptions()
        phraseOpts.mode = .passphrase
        phraseOpts.wordCount = 5
        phraseOpts.separator = "-"
        phraseOpts.appendNumber = true
        let phrase = PasswordGenerator.generate(options: phraseOpts)
        XCTAssertEqual(phrase.split(separator: "-").count, 6)

        XCTAssertEqual(PasswordGenerator.assessStrength(of: "12345"), .veryWeak)
        XCTAssertLessThanOrEqual(PasswordGenerator.assessStrength(of: "password123"), .weak)
    }

    func testSecurityAuditDetectsWeakReusedAndOld() {
        let twoYearsAgo = Calendar.current.date(byAdding: .year, value: -2, to: Date())!
        let entries = [
            VaultEntry(title: "Weak1", password: "abc"),
            VaultEntry(title: "ReusedA", password: "Unique!Shared#Password99"),
            VaultEntry(title: "ReusedB", password: "Unique!Shared#Password99"),
            VaultEntry(title: "OldStrong", password: "V3ry!StR0ng&OldPassphrase#2024", passwordChangedAt: twoYearsAgo),
            VaultEntry(title: "FreshStrong", password: PasswordGenerator.generate())
        ]

        let report = SecurityAudit.analyze(entries: entries)
        XCTAssertEqual(report.totalCount, 5)
        XCTAssertEqual(report.weakEntries.map(\.title), ["Weak1"])
        XCTAssertEqual(Set(report.reusedEntries.map(\.title)), ["ReusedA", "ReusedB"])
        XCTAssertEqual(report.oldEntries.map(\.title), ["OldStrong"])
        XCTAssertLessThan(report.healthScore, 100)
    }

    func testKeychainRoundTrip() throws {
        let testKeychain = KeychainService(service: "com.passsafe.macos.test.\(UUID().uuidString)")
        defer { testKeychain.clearBiometricData() }

        XCTAssertFalse(testKeychain.hasBiometricKey())
        let fakeDEK = try VaultCrypto.generateDEK()
        let fakeDomain = Data([1, 2, 3, 4])

        try testKeychain.storeBiometricDEK(fakeDEK, domainState: fakeDomain)
        XCTAssertTrue(testKeychain.hasBiometricKey())
        XCTAssertEqual(try testKeychain.loadBiometricDEK(), fakeDEK)
        XCTAssertEqual(testKeychain.loadDomainState(), fakeDomain)

        testKeychain.clearBiometricData()
        XCTAssertFalse(testKeychain.hasBiometricKey())
    }

    func testBackwardCompatibleLegacyVaultDecoding() throws {
        // Simulates an entry saved before colorHex & sortOrder existed
        let legacyJSON = """
        {
          "schemaVersion": 1,
          "updatedAt": "2026-12-30T06:00:00Z",
          "entries": [
            {
              "id": "11111111-1111-1111-1111-111111111111",
              "title": "Legacy Site",
              "username": "user@example.com",
              "password": "Legacy!Password#1",
              "url": "https://example.com",
              "category": "Finance",
              "notes": "Saved earlier",
              "isFavorite": true,
              "customFields": [],
              "createdAt": "2026-12-30T06:00:00Z",
              "updatedAt": "2026-12-30T06:00:00Z",
              "passwordChangedAt": "2026-12-30T06:00:00Z"
            }
          ]
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload = try decoder.decode(VaultPayload.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(payload.entries.count, 1)
        XCTAssertNil(payload.entries[0].colorHex)
        XCTAssertNil(payload.entries[0].sortOrder)
        XCTAssertEqual(payload.entries[0].effectiveColorHex, VaultCategory.finance.accentHex)
        XCTAssertNil(payload.entries[0].colorTagName)
    }

    func testColorCodeAndCustomSortOrderPersist() throws {
        let a = VaultEntry(title: "Alpha", password: "Strong!Password1", colorHex: "#F43F5E", sortOrder: 2)
        let b = VaultEntry(title: "Beta", password: "Strong!Password2", colorHex: "#6366F1", sortOrder: 0)
        let c = VaultEntry(title: "Gamma", password: "Strong!Password3", sortOrder: 1)

        XCTAssertEqual(a.effectiveColorHex, "#F43F5E")
        XCTAssertEqual(a.colorTagName, "Rose")
        XCTAssertEqual(b.colorTagName, "Indigo")
        XCTAssertEqual(c.effectiveColorHex, VaultCategory.logins.accentHex)

        let payload = VaultPayload(entries: [a, b, c])
        let (env, _) = try VaultCrypto.createEnvelope(
            payload: payload,
            masterPassword: "MasterPassword#2026",
            iterations: fastTestIterations
        )
        let (opened, _) = try VaultCrypto.openEnvelope(
            try VaultEnvelope.parse(from: env.serialize()),
            masterPassword: "MasterPassword#2026"
        )
        let sorted = opened.entries.sorted { ($0.sortOrder ?? Int.max) < ($1.sortOrder ?? Int.max) }
        XCTAssertEqual(sorted.map(\.title), ["Beta", "Gamma", "Alpha"])
        XCTAssertEqual(sorted[2].colorHex, "#F43F5E")
    }

    @MainActor
    func testVaultStoreReorderAndColorUpdate() async {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PassSafeStoreTest-\(UUID().uuidString)", isDirectory: true)
        let suiteName = "com.passsafe.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            try? FileManager.default.removeItem(at: tempDir)
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = VaultStore(
            storage: VaultStorage(directoryURL: tempDir),
            keychain: KeychainService(service: suiteName),
            defaults: defaults,
            kdfIterations: fastTestIterations
        )

        let created = await store.createVault(masterPassword: "StrongMasterPassword!", enableTouchID: false)
        XCTAssertTrue(created)

        let e1 = VaultEntry(title: "First", password: "Password!111")
        let e2 = VaultEntry(title: "Second", password: "Password!222")
        let e3 = VaultEntry(title: "Third", password: "Password!333")
        store.addEntry(e1)
        store.addEntry(e2)
        store.addEntry(e3)

        XCTAssertTrue(store.setEntryColor(id: e1.id, colorHex: "#EC4899"))
        XCTAssertEqual(store.entries.first { $0.id == e1.id }?.colorHex, "#EC4899")

        XCTAssertTrue(store.reorderEntries(
            orderedVisibleIDs: [e1.id, e3.id, e2.id],
            fullBaseOrderIDs: [e3.id, e2.id, e1.id]
        ))
        XCTAssertEqual(store.sortOption, .custom)
        XCTAssertEqual(store.entries.map(\.title), ["First", "Third", "Second"])
    }
}
