import XCTest
import AppKit
import Compression
@testable import AuraNotchCore

@MainActor
final class AuraNotchCoreTests: XCTestCase {

    func testScreenNotchGeometryBuiltInVsExternalMonitor() {
        // 1. Built-in MacBook Pro 14" with physical notch (safeAreaTop = 37)
        let builtIn = ScreenNotchGeometry(
            screenWidth: 1512,
            screenHeight: 982,
            safeAreaTop: 37,
            leftAuxiliaryWidth: 660,
            rightAuxiliaryWidth: 660,
            systemStatusBarThickness: 24,
            userWidthOffset: 0,
            userHeightOffset: 0,
            hideSongTextInCompact: false
        )
        XCTAssertTrue(builtIn.hasPhysicalNotch)
        XCTAssertEqual(builtIn.hardwareNotchWidth, 192, accuracy: 0.1)
        XCTAssertEqual(builtIn.compactHeight, 37, accuracy: 0.1)
        XCTAssertEqual(builtIn.compactWidth, 192 + (86 * 2), accuracy: 0.1)
        XCTAssertEqual(builtIn.expandedWidth, 640, accuracy: 0.1)
        XCTAssertEqual(builtIn.expandedHeight, 316, accuracy: 0.1)

        // Built-in with independent compact vs expanded offsets: expanded offsets must NOT mutate compact size, and vice versa
        let compactNarrow = ScreenNotchGeometry(
            screenWidth: 1512,
            screenHeight: 982,
            safeAreaTop: 32,
            leftAuxiliaryWidth: 663,
            rightAuxiliaryWidth: 664,
            systemStatusBarThickness: 22,
            compactWidthOffset: -40,
            compactHeightOffset: 12,
            userWidthOffset: 120,
            userHeightOffset: 100,
            hideSongTextInCompact: true
        )
        XCTAssertEqual(compactNarrow.compactWidth, 185 + (56 * 2) - 40, accuracy: 0.1)
        XCTAssertEqual(compactNarrow.compactHeight, 32 + 12, accuracy: 0.1)
        XCTAssertEqual(compactNarrow.expandedWidth, 640 + 120, accuracy: 0.1)
        XCTAssertEqual(compactNarrow.expandedHeight, 316 + 100, accuracy: 0.1)

        // Legacy settings JSON without `compactWidthOffset` migrates `widthOffset` cleanly while preserving explicit values
        let legacyJSON = Data(#"{"widthOffset": -48, "heightOffset": 40}"#.utf8)
        let migrated = try! JSONDecoder().decode(AuraNotchSettings.self, from: legacyJSON)
        XCTAssertEqual(migrated.widthOffset, -48, accuracy: 0.1)
        XCTAssertEqual(migrated.compactWidthOffset, -48, accuracy: 0.1)
        XCTAssertEqual(migrated.heightOffset, 40, accuracy: 0.1)
        XCTAssertEqual(migrated.compactHeightOffset, 0, accuracy: 0.1)

        let explicitJSON = Data(#"{"compactWidthOffset": -60, "compactHeightOffset": -6, "widthOffset": 80, "heightOffset": 40}"#.utf8)
        let explicit = try! JSONDecoder().decode(AuraNotchSettings.self, from: explicitJSON)
        XCTAssertEqual(explicit.compactWidthOffset, -60, accuracy: 0.1)
        XCTAssertEqual(explicit.compactHeightOffset, -6, accuracy: 0.1)
        XCTAssertEqual(explicit.widthOffset, 80, accuracy: 0.1)
        XCTAssertEqual(explicit.heightOffset, 40, accuracy: 0.1)

        // Built-in with centered lyrics strip: adds 20pt under camera notch while keeping slim 64pt wings
        let builtInLyricsStrip = ScreenNotchGeometry(
            screenWidth: 1512,
            screenHeight: 982,
            safeAreaTop: 32,
            leftAuxiliaryWidth: 663,
            rightAuxiliaryWidth: 664,
            systemStatusBarThickness: 22,
            userWidthOffset: 0,
            userHeightOffset: 0,
            hideSongTextInCompact: false,
            showCenteredLyricsStrip: true
        )
        XCTAssertEqual(builtInLyricsStrip.compactHeight, 32 + 20, accuracy: 0.1)
        XCTAssertEqual(builtInLyricsStrip.compactWidth, 185 + (64 * 2), accuracy: 0.1)

        // External non-notch monitor with centered lyrics: zero extra height (lyrics sit in center of top bar)
        let externalLyrics = ScreenNotchGeometry(
            screenWidth: 1920,
            screenHeight: 1080,
            safeAreaTop: 0,
            leftAuxiliaryWidth: nil,
            rightAuxiliaryWidth: nil,
            systemStatusBarThickness: 24,
            userWidthOffset: 0,
            userHeightOffset: 0,
            hideSongTextInCompact: false,
            showCenteredLyricsStrip: true
        )
        XCTAssertEqual(externalLyrics.compactHeight, 24, accuracy: 0.1)

        // 2. External monitor without physical notch (safeAreaTop = 0, statusBar = 24)
        let external = ScreenNotchGeometry(
            screenWidth: 2560,
            screenHeight: 1440,
            safeAreaTop: 0,
            leftAuxiliaryWidth: nil,
            rightAuxiliaryWidth: nil,
            systemStatusBarThickness: 24,
            userWidthOffset: 0,
            userHeightOffset: 0,
            hideSongTextInCompact: true
        )
        XCTAssertFalse(external.hasPhysicalNotch)
        // Must match menu bar thickness (24pt) so it does not pierce below the external screen menu bar
        XCTAssertEqual(external.compactHeight, 24, accuracy: 0.1)
        XCTAssertLessThan(external.compactWidth, builtIn.compactWidth)
    }

    func testNumberedCalendarGridGenerator() {
        let cal = Calendar(identifier: .gregorian)
        let refDate = Date(timeIntervalSince1970: 1_762_656_000)
        let key = CalendarGridGenerator.dayKey(for: refDate, calendar: cal)
        let todos = [
            TodoItem(title: "Task 1", status: .completed, dueDate: refDate),
            TodoItem(title: "Task 2", status: .backlog, dueDate: refDate)
        ]
        let focusMap = [key: 50]

        let monthCells = CalendarGridGenerator.generateCells(
            for: .month,
            referenceDate: refDate,
            todos: todos,
            focusMinutesByDayKey: focusMap,
            calendar: cal
        )
        XCTAssertFalse(monthCells.isEmpty)
        XCTAssertEqual(monthCells.count % 7, 0)
        // Verify every cell has a valid explicit dayNumber (1...31)
        for cell in monthCells {
            XCTAssertTrue((1...31).contains(cell.dayNumber), "Day number must be 1...31, got \(cell.dayNumber)")
        }

        let targetCell = monthCells.first { $0.id == key }
        XCTAssertNotNil(targetCell)
        XCTAssertEqual(targetCell?.completedTasksCount, 1)
        XCTAssertEqual(targetCell?.totalTasksCount, 2)
        XCTAssertEqual(targetCell?.focusMinutes, 50)
        XCTAssertEqual(targetCell?.checkInIntensity, 3)

        let weekCells = CalendarGridGenerator.generateCells(
            for: .week,
            referenceDate: refDate,
            todos: todos,
            focusMinutesByDayKey: focusMap,
            calendar: cal
        )
        XCTAssertEqual(weekCells.count, 7)
    }

    func testLRCParserExpandsRepeatedLyricsInPlaybackOrder() {
        let lines = LRCParser.parse("""
        [ti:Song]
        [00:10.50][01:02.00] [Chorus] Hello
        [00:25]Verse
        [01:03][01:04]
        """)

        XCTAssertEqual(lines.map(\.timeSeconds), [10.5, 25, 62])
        XCTAssertEqual(lines.map(\.text), ["[Chorus] Hello", "Verse", "[Chorus] Hello"])
    }

    func testLRCParserAndActiveNextLineResolution() {
        let rawLRC = """
        [00:00.00]First line of song
        [00:06.50]Second line of song
        [00:12.00]Third line of song
        """
        let lines = LRCParser.parse(rawLRC)
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[0].timeSeconds, 0.0, accuracy: 0.01)
        XCTAssertEqual(lines[1].timeSeconds, 6.5, accuracy: 0.01)
        XCTAssertEqual(lines[2].timeSeconds, 12.0, accuracy: 0.01)

        let atSevenSec = LRCParser.activeAndNextLine(in: lines, at: 7.2, loopDuration: 20.0)
        XCTAssertEqual(atSevenSec.current?.text, "Second line of song")
        XCTAssertEqual(atSevenSec.next?.text, "Third line of song")
        XCTAssertEqual(atSevenSec.index, 1)

        // Wrap-around next line at the end
        let atFifteenSec = LRCParser.activeAndNextLine(in: lines, at: 15.0, loopDuration: 20.0)
        XCTAssertEqual(atFifteenSec.current?.text, "Third line of song")
        XCTAssertEqual(atFifteenSec.next?.text, "First line of song")
    }

    func testFileShelfImageConversionAndZipArchiving() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("AuraNotchTestShelf_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Create a real PNG image
        let imgSize = NSSize(width: 64, height: 64)
        let img = NSImage(size: imgSize)
        img.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: imgSize)).fill()
        img.unlockFocus()

        let pngURL = tempDir.appendingPathComponent("test_icon.png")
        let tiffData = try XCTUnwrap(img.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiffData))
        let pngData = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try pngData.write(to: pngURL)

        let shelfItem = try XCTUnwrap(FileShelfService.makeShelfItem(from: pngURL))
        XCTAssertTrue(shelfItem.isImage)
        XCTAssertGreaterThan(shelfItem.fileSizeBytes, 0)

        // Convert to JPEG
        let convertedJPEG = try XCTUnwrap(FileShelfService.convertImageItem(shelfItem, to: .jpegCompressed, outputDirectory: tempDir))
        XCTAssertEqual(convertedJPEG.fileExtension, "jpg")
        XCTAssertTrue(FileManager.default.fileExists(atPath: convertedJPEG.filePath))

        // Compress to ZIP archive
        let zipItem = try XCTUnwrap(FileShelfService.compressItemsToZip([shelfItem, convertedJPEG], outputDirectory: tempDir))
        XCTAssertEqual(zipItem.fileExtension, "zip")
        XCTAssertTrue(FileManager.default.fileExists(atPath: zipItem.filePath))
        XCTAssertGreaterThan(zipItem.fileSizeBytes, 0)
    }

    func testStoreTodoPomodoroAndAgentApprovalPersistence() throws {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_test_store_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false)
        let initialCount = store.todos.count

        store.addTodo(title: "Ship AuraNotch Native App", categoryTag: "Release", priority: .urgent, estimatedPomodoros: 3)
        XCTAssertEqual(store.todos.count, initialCount + 1)

        let addedTodo = try XCTUnwrap(store.todos.first)
        store.linkedTodoId = addedTodo.id

        // Simulate completing a Pomodoro focus session
        store.pomodoroConfig = PomodoroConfiguration(focusMinutes: 1, shortBreakMinutes: 1, longBreakMinutes: 5, cyclesBeforeLongBreak: 2)
        store.resetPomodoro(to: .focus)
        store.isPomodoroRunning = true
        store.pomodoroRemainingSeconds = 1
        store.tickPomodoroOneSecond()

        // Should have transitioned to shortBreak, recorded 1 session, and incremented linkedTodo.completedPomodoros
        XCTAssertEqual(store.pomodoroPhase, .shortBreak)
        XCTAssertEqual(store.completedFocusCyclesInStreak, 1)
        let updatedTodo = try XCTUnwrap(store.todos.first { $0.id == addedTodo.id })
        XCTAssertEqual(updatedTodo.completedPomodoros, 1)
        XCTAssertEqual(updatedTodo.status, .inProgress)

        // Test AI Agent proposal approval
        if let firstMsgId = store.aiMessages.first?.id {
            let beforeTodos = store.todos.count
            store.approveAgentProposal(messageId: firstMsgId)
            XCTAssertGreaterThan(store.todos.count, beforeTodos)
        }

        // Reload store from disk and verify persistence
        let reloadedStore = AuraNotchStore(customStorageURL: tempURL, startTimers: false)
        XCTAssertEqual(reloadedStore.todos.count, store.todos.count)
    }

    func testEdgeCasesEmptyInputsAndClampingBoundaries() {
        // 1. Extreme negative offsets in ScreenNotchGeometry must clamp safely
        let clampedGeometry = ScreenNotchGeometry(
            screenWidth: 1440,
            screenHeight: 900,
            safeAreaTop: 0,
            leftAuxiliaryWidth: nil,
            rightAuxiliaryWidth: nil,
            systemStatusBarThickness: 24,
            compactWidthOffset: -999,
            compactHeightOffset: -999,
            userWidthOffset: -999,
            userHeightOffset: -999,
            hideSongTextInCompact: true
        )
        XCTAssertGreaterThanOrEqual(clampedGeometry.compactWidth, 200)
        XCTAssertGreaterThanOrEqual(clampedGeometry.compactHeight, 22)
        XCTAssertGreaterThanOrEqual(clampedGeometry.expandedWidth, 540)
        XCTAssertGreaterThanOrEqual(clampedGeometry.expandedHeight, 230)

        // 2. Empty, metadata-only, and untimed fallback LRC input
        XCTAssertTrue(LRCParser.parse("   \n  ").isEmpty)
        XCTAssertTrue(LRCParser.parse("[ti:Song Title]\n[ar:Artist]\n[invalid]text\n[00:05.00]   ").isEmpty)
        let untimedFallback = LRCParser.parse("Untimed line one\nUntimed line two")
        XCTAssertEqual(untimedFallback.count, 2)
        XCTAssertEqual(untimedFallback[0].timeSeconds, 0.0, accuracy: 0.01)
        XCTAssertEqual(untimedFallback[1].timeSeconds, 5.0, accuracy: 0.01)
        let emptyLookup = LRCParser.activeAndNextLine(in: [], at: 10.0)
        XCTAssertNil(emptyLookup.current)
        XCTAssertNil(emptyLookup.next)
        XCTAssertEqual(emptyLookup.index, 0)

        // 3. Empty FileShelf operations
        let tempDir = FileManager.default.temporaryDirectory
        XCTAssertNil(FileShelfService.compressItemsToZip([], outputDirectory: tempDir))
        let missingURL = tempDir.appendingPathComponent("non_existent_\(UUID().uuidString).png")
        XCTAssertNil(FileShelfService.makeShelfItem(from: missingURL))

        // 4. TimeProgressCalculator boundaries
        let now = Date()
        let dayProg = TimeProgressCalculator.progress(for: .timeProgressDay, at: now)
        let weekProg = TimeProgressCalculator.progress(for: .timeProgressWeek, at: now)
        let yearProg = TimeProgressCalculator.progress(for: .timeProgressYear, at: now)
        XCTAssertTrue((0.0...1.0).contains(dayProg.fraction))
        XCTAssertTrue((0.0...1.0).contains(weekProg.fraction))
        XCTAssertTrue((0.0...1.0).contains(yearProg.fraction))
        XCTAssertTrue(dayProg.label.hasPrefix("日 "))
        XCTAssertTrue(weekProg.label.hasPrefix("周 "))
        XCTAssertTrue(yearProg.label.hasPrefix("年 "))
    }

    func testEdgeCasesBlankTodoLongBreakAndAgentProposalRejection() throws {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_edge_store_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false)
        let startTodoCount = store.todos.count

        // Whitespace-only Todo should be ignored
        store.addTodo(title: "   \n\t  ")
        XCTAssertEqual(store.todos.count, startTodoCount)

        // Pomodoro Long Break after 2 focus cycles
        store.pomodoroConfig = PomodoroConfiguration(
            focusMinutes: 1,
            shortBreakMinutes: 1,
            longBreakMinutes: 15,
            cyclesBeforeLongBreak: 2,
            autoStartNextPhase: false,
            playSoundOnCompletion: false
        )
        store.completedFocusCyclesInStreak = 1
        store.resetPomodoro(to: .focus)
        store.isPomodoroRunning = true
        store.pomodoroRemainingSeconds = 1
        store.tickPomodoroOneSecond()

        // 2nd cycle completed -> should enter .longBreak and pause since autoStartNextPhase == false
        XCTAssertEqual(store.pomodoroPhase, .longBreak)
        XCTAssertFalse(store.isPomodoroRunning)
        XCTAssertEqual(store.pomodoroRemainingSeconds, 15 * 60)

        // Rejecting an AI Agent proposal must mark isApproved = false without adding Todos
        if let firstMsgId = store.aiMessages.first(where: { $0.agentActionProposal != nil })?.id {
            store.rejectAgentProposal(messageId: firstMsgId)
            let updatedMsg = try XCTUnwrap(store.aiMessages.first { $0.id == firstMsgId })
            XCTAssertEqual(updatedMsg.agentActionProposal?.isApproved, false)
            XCTAssertEqual(store.todos.count, startTodoCount)
        }
    }

    func testHotkeyMatcherDirectoryShelfAndWeatherCityPreservation() throws {
        // 1. HotkeyMatcher layout-independent matching for Option+1 and Option+~
        XCTAssertTrue(HotkeyMatcher.matchesOption1(keyCode: 18, hasOption: true, hasCommand: false, hasControl: false, charactersIgnoringModifiers: "¡"))
        XCTAssertFalse(HotkeyMatcher.matchesOption1(keyCode: 18, hasOption: true, hasCommand: true, hasControl: false, charactersIgnoringModifiers: "1"))
        XCTAssertTrue(HotkeyMatcher.matchesOptionTilde(keyCode: 50, hasOption: true, hasCommand: false, hasControl: false, charactersIgnoringModifiers: "`"))
        XCTAssertFalse(HotkeyMatcher.matchesOptionTilde(keyCode: 50, hasOption: false, hasCommand: false, hasControl: false, charactersIgnoringModifiers: "`"))

        // 2. Directory Shelf sizing & duplicate filename ZIP deduplication
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("TestDirShelf_\(UUID().uuidString)", isDirectory: true)
        let subA = tempRoot.appendingPathComponent("subA", isDirectory: true)
        let subB = tempRoot.appendingPathComponent("subB", isDirectory: true)
        try FileManager.default.createDirectory(at: subA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: subB, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fileA = subA.appendingPathComponent("notes.txt")
        let fileB = subB.appendingPathComponent("notes.txt")
        try Data("Hello A".utf8).write(to: fileA)
        try Data("Hello B longer".utf8).write(to: fileB)

        let dirItem = try XCTUnwrap(FileShelfService.makeShelfItem(from: subA))
        XCTAssertTrue(dirItem.isDirectory)
        XCTAssertFalse(dirItem.isImage)
        XCTAssertGreaterThan(dirItem.fileSizeBytes, 0)

        let itemA = try XCTUnwrap(FileShelfService.makeShelfItem(from: fileA))
        let itemB = try XCTUnwrap(FileShelfService.makeShelfItem(from: fileB))
        let zipDupes = try XCTUnwrap(FileShelfService.compressItemsToZip([itemA, itemB], outputDirectory: tempRoot))
        XCTAssertTrue(FileManager.default.fileExists(atPath: zipDupes.filePath))

        // 3. WeatherService custom city name preservation
        let resolved = WeatherService.resolvePresetOrCleanedCity("拉萨")
        XCTAssertEqual(resolved.displayName, "拉萨")
        XCTAssertNil(resolved.coordinate)
    }

    func testAPIKeyStoredInSecretStoreNeverWrittenToDiskJSONAndMigratesLegacy() throws {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_secret_test_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let secretStore = InMemorySecretStore()
        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false, secretStore: secretStore)
        let secretValue = "sk-test-keychain-987654321"
        store.settings.aiAPIKey = secretValue
        store.saveStateToDisk(immediate: true)

        // 1. Secret must be saved in secretStore and NEVER appear in disk JSON
        XCTAssertEqual(secretStore.readSecret(account: AuraNotchSecretAccount.aiAPIKey), secretValue)
        let jsonString = try String(contentsOf: tempURL, encoding: .utf8)
        XCTAssertFalse(jsonString.contains(secretValue), "Plaintext API key must never be written to JSON on disk")

        // 2. Reloading must hydrate the API key back from secretStore
        let reloaded = AuraNotchStore(customStorageURL: tempURL, startTimers: false, secretStore: secretStore)
        XCTAssertEqual(reloaded.settings.aiAPIKey, secretValue)

        // 3. Legacy JSON containing plaintext aiAPIKey must auto-migrate to secretStore and scrub disk JSON
        let legacyURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_legacy_secret_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: legacyURL) }

        let legacySecret = "sk-legacy-plaintext-456789"
        let injectedJSON = jsonString.replacingOccurrences(
            of: "\"weatherCity\"",
            with: "\"aiAPIKey\":\"\(legacySecret)\",\"weatherCity\""
        )
        try Data(injectedJSON.utf8).write(to: legacyURL)

        let freshSecretStore = InMemorySecretStore()
        let migrated = AuraNotchStore(customStorageURL: legacyURL, startTimers: false, secretStore: freshSecretStore)
        XCTAssertEqual(migrated.settings.aiAPIKey, legacySecret)
        XCTAssertEqual(freshSecretStore.readSecret(account: AuraNotchSecretAccount.aiAPIKey), legacySecret)
        let scrubbedJSON = try String(contentsOf: legacyURL, encoding: .utf8)
        XCTAssertFalse(scrubbedJSON.contains(legacySecret), "Legacy plaintext API key must be scrubbed after Keychain migration")
    }

    func testAIAssistantMultimodalVisionPayloadAndMultiTurnHistory() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("AuraNotchVisionTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let imgURL = tempDir.appendingPathComponent("sample.png")
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: 32,
                pixelsHigh: 32,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )
        let pngData = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try pngData.write(to: imgURL)

        let history = [
            AIChatMessage(role: .user, content: "Earlier question", modelBadge: "You"),
            AIChatMessage(role: .assistant, content: "Earlier answer", modelBadge: "DeepSeek-V3")
        ]

        let payload = AIAssistantService.buildRequestPayload(
            prompt: "Describe this UI screenshot",
            attachedImagePaths: [imgURL.path],
            history: history,
            modelIdentifier: "gpt-4o",
            stream: true
        )

        XCTAssertEqual(payload["model"] as? String, "gpt-4o")
        XCTAssertEqual(payload["stream"] as? Bool, true)

        let messages = try XCTUnwrap(payload["messages"] as? [[String: Any]])
        // system + 2 history + 1 current user = 4 messages
        XCTAssertEqual(messages.count, 4)
        XCTAssertEqual(messages[0]["role"] as? String, "system")
        XCTAssertEqual(messages[1]["content"] as? String, "Earlier question")
        XCTAssertEqual(messages[2]["content"] as? String, "Earlier answer")

        let userContent = try XCTUnwrap(messages[3]["content"] as? [[String: Any]])
        XCTAssertEqual(userContent.count, 2)
        XCTAssertEqual(userContent[0]["type"] as? String, "text")
        XCTAssertEqual(userContent[0]["text"] as? String, "Describe this UI screenshot")
        XCTAssertEqual(userContent[1]["type"] as? String, "image_url")
        let imageObj = try XCTUnwrap(userContent[1]["image_url"] as? [String: String])
        let dataURL = try XCTUnwrap(imageObj["url"])
        XCTAssertTrue(dataURL.hasPrefix("data:image/jpeg;base64,"))
        XCTAssertGreaterThan(dataURL.count, 64)
    }

    func testAIAssistantSSEDeltaParsingAndStructuredAgentProposals() throws {
        // 1. SSE delta line parsing
        XCTAssertEqual(
            AIAssistantService.parseSSEDeltaLine("data: {\"choices\":[{\"delta\":{\"content\":\"Hello \"}}]}"),
            "Hello "
        )
        XCTAssertNil(AIAssistantService.parseSSEDeltaLine("data: [DONE]"))
        XCTAssertNil(AIAssistantService.parseSSEDeltaLine("data: {\"choices\":[{\"delta\":{}}]}"))
        XCTAssertNil(AIAssistantService.parseSSEDeltaLine(": keepalive"))

        // 2. Structured model-emitted agent proposal extraction
        let rawModelReply = """
        Here is your release plan:
        1. Ship Keychain storage
        2. Enable SSE streaming

        ```auranotch-action
        {"actionType":"createTodos","title":"Add 2 release tasks","payloadText":"1. Ship Keychain storage\\n2. Enable SSE streaming"}
        ```
        """
        let extracted = AIAssistantService.extractAgentProposal(from: rawModelReply)
        XCTAssertFalse(extracted.cleanedContent.contains("auranotch-action"))
        XCTAssertTrue(extracted.cleanedContent.contains("Ship Keychain storage"))
        let proposal = try XCTUnwrap(extracted.proposal)
        XCTAssertEqual(proposal.actionType, .createTodos)
        XCTAssertEqual(proposal.title, "Add 2 release tasks")

        // 3. Ordinary reply without fence must NOT synthesize fake proposals
        let ordinary = AIAssistantService.extractAgentProposal(from: "Sure, let's discuss your todo architecture and pomodoro theory.")
        XCTAssertNil(ordinary.proposal)

        // 4. Streaming preview hides in-progress action fence
        let partial = "Done planning!\n```auranotch-action\n{\"actionType\":\"crea"
        XCTAssertEqual(AIAssistantService.visibleStreamingText(from: partial), "Done planning!")
    }

    func testAIAssistantUnconfiguredKeyReturnsHonestGuidance() async {
        let service = AIAssistantService()
        let reply = await service.generateReply(
            prompt: "帮我翻译这段话并拆解待办计划",
            attachedImagePaths: [],
            model: .deepSeekV3,
            customBaseURL: "",
            customModelName: "",
            apiKey: ""
        )
        XCTAssertNil(reply.agentActionProposal)
        XCTAssertTrue(reply.content.contains("Keychain"))
        XCTAssertTrue(reply.modelBadge.contains("未配置"))
    }

    func testLiveActivityURLCommandParserAndStoreExecution() throws {
        // 1. Parse progress command with percent clamping
        let progressURL = try XCTUnwrap(URL(string: "auranotch://progress?id=codex&title=Codex%20Refactor&subtitle=Running%20tests&percent=65&state=running"))
        let parsedProgress = try XCTUnwrap(NotchURLCommandParser.parse(progressURL))
        guard case .progress(let task) = parsedProgress else {
            return XCTFail("Expected .progress command")
        }
        XCTAssertEqual(task.id, "codex")
        XCTAssertEqual(task.title, "Codex Refactor")
        XCTAssertEqual(task.subtitle, "Running tests")
        XCTAssertEqual(task.progress ?? -1, 0.65, accuracy: 0.001)
        XCTAssertEqual(task.state, .running)

        // 2. Reject wrong scheme or missing title
        XCTAssertNil(NotchURLCommandParser.parse(try XCTUnwrap(URL(string: "https://example.com/notify?title=Hi"))))
        XCTAssertNil(NotchURLCommandParser.parse(try XCTUnwrap(URL(string: "auranotch://notify?subtitle=NoTitle"))))

        // 3. Execute URL commands directly against AuraNotchStore (enforcing urlBridgeToken across notify/progress/clear-progress/pomodoro)
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_url_test_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false, urlBridgeToken: "test-secret")
        // Unauthenticated progress & notify URLs must be rejected when urlBridgeToken is configured
        XCTAssertFalse(store.handleURLCommand(progressURL))
        XCTAssertNil(store.activeLiveTask)
        let unauthNotifyURL = try XCTUnwrap(URL(string: "auranotch://notify?title=Spoofed"))
        XCTAssertFalse(store.handleURLCommand(unauthNotifyURL))
        XCTAssertNil(store.activeLiveNotification)

        // Authenticated progress & clear-progress succeed
        let authProgressURL = try XCTUnwrap(URL(string: "auranotch://progress?id=codex&title=Codex%20Refactor&subtitle=Running%20tests&percent=65&state=running&token=test-secret"))
        XCTAssertTrue(store.handleURLCommand(authProgressURL))
        XCTAssertEqual(store.activeLiveTask?.id, "codex")
        XCTAssertEqual(store.activeLiveTask?.progress ?? -1, 0.65, accuracy: 0.001)

        // Unauthenticated clear-progress is rejected; authenticated succeeds
        let unauthClearURL = try XCTUnwrap(URL(string: "auranotch://clear-progress?id=codex"))
        XCTAssertFalse(store.handleURLCommand(unauthClearURL))
        XCTAssertNotNil(store.activeLiveTask)
        let clearURL = try XCTUnwrap(URL(string: "auranotch://clear-progress?id=codex&token=test-secret"))
        XCTAssertTrue(store.handleURLCommand(clearURL))
        XCTAssertNil(store.activeLiveTask)

        // Unauthenticated pomodoro URL must be rejected when urlBridgeToken is set
        let unauthPomoURL = try XCTUnwrap(URL(string: "auranotch://pomodoro?action=start&minutes=30&task=Review%20PR%204"))
        XCTAssertFalse(store.handleURLCommand(unauthPomoURL))
        XCTAssertFalse(store.isPomodoroRunning)

        // Authenticated pomodoro URL with valid token succeeds
        let pomoURL = try XCTUnwrap(URL(string: "auranotch://pomodoro?action=start&minutes=30&task=Review%20PR%204&token=test-secret"))
        XCTAssertTrue(store.handleURLCommand(pomoURL))
        XCTAssertTrue(store.isPomodoroRunning)
        XCTAssertEqual(store.pomodoroConfig.focusMinutes, 30)
        XCTAssertEqual(store.todos.first?.title, "Review PR 4")
    }

    func testNotchMotionStateSmoothingAndIdleStability() {
        let motion = NotchMotionState()
        XCTAssertEqual(motion.audioSpectrumBars, NotchMotionState.idleSpectrumBars)

        // Real synth bars blend smoothly into bounds
        let realBars = [0.9, 0.8, 0.7, 0.6, 0.5, 0.4, 0.3, 0.2]
        motion.tickSpectrum(isPlaying: true, realSynthBars: realBars)
        XCTAssertNotEqual(motion.audioSpectrumBars, NotchMotionState.idleSpectrumBars)
        for v in motion.audioSpectrumBars {
            XCTAssertTrue((0.14...0.98).contains(v))
        }

        // Stopping playback returns cleanly to idle bars
        motion.tickSpectrum(isPlaying: false, realSynthBars: nil)
        XCTAssertEqual(motion.audioSpectrumBars, NotchMotionState.idleSpectrumBars)

        // Pet movement bounces cleanly between boundaries
        motion.petHorizontalOffset = 51.0
        motion.petMovingRight = true
        motion.tickPet(enabled: true)
        XCTAssertFalse(motion.petMovingRight)
    }

    func testCorruptedStateJSONBackupAndSchemaBackwardCompatibility() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("AuraNotchBackupTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. Corrupted JSON must be backed up instead of silently discarded
        let corruptedURL = tempDir.appendingPathComponent("state.json")
        try Data("{ invalid json !!!".utf8).write(to: corruptedURL)
        _ = AuraNotchStore(customStorageURL: corruptedURL, startTimers: false)
        let files = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        XCTAssertTrue(files.contains(where: { $0.contains("corrupted") }), "Corrupted state JSON must be backed up")

        // 2. Partial JSON with unknown enum values & out-of-range numbers must decode safely and clamp
        let partialJSON = """
        {
          "settings": {
            "morphology": "futureUnknownShape",
            "enabledCockpitWidgets": ["weatherForecast", "removedLegacyWidget"],
            "collapseDebounceMs": 99999,
            "bedtimeHour": 42
          },
          "pomodoroConfig": {
            "focusMinutes": -10,
            "shortBreakMinutes": 500
          }
        }
        """
        let partialURL = tempDir.appendingPathComponent("partial.json")
        try Data(partialJSON.utf8).write(to: partialURL)

        let store = AuraNotchStore(customStorageURL: partialURL, startTimers: false)
        XCTAssertEqual(store.settings.morphology, .classicNotch)
        XCTAssertEqual(store.settings.enabledCockpitWidgets, [.weatherForecast])
        XCTAssertEqual(store.settings.collapseDebounceMs, 2000)
        XCTAssertEqual(store.settings.bedtimeHour, 23)
        XCTAssertEqual(store.pomodoroConfig.focusMinutes, 1)
        XCTAssertEqual(store.pomodoroConfig.shortBreakMinutes, 60)
    }

    func testKeychainMigrationPreservesDiskSecretWhenWriteFails() throws {
        struct FailingSecretStore: SecretStorage {
            func readSecret(account: String) -> String? { nil }
            func writeSecret(_ value: String, account: String) -> Bool { false }
            func deleteSecret(account: String) -> Bool { false }
        }

        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_fail_keychain_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let legacySecret = "sk-must-not-be-lost-123"
        let json = """
        {"settings":{"aiAPIKey":"\(legacySecret)","weatherCity":"上海"}}
        """
        try Data(json.utf8).write(to: tempURL)

        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false, secretStore: FailingSecretStore())
        XCTAssertEqual(store.settings.aiAPIKey, legacySecret)
        let onDisk = try String(contentsOf: tempURL, encoding: .utf8)
        XCTAssertTrue(onDisk.contains(legacySecret), "Legacy key must remain on disk if Keychain write fails")
    }

    func testURLBridgeSecurityTokenAndPayloadLengthClamping() throws {
        // 1. Overlong title & NaN percent clamping
        let longTitle = String(repeating: "A", count: 300)
        let url = try XCTUnwrap(URL(string: "auranotch://progress?id=t1&title=\(longTitle)&percent=nan"))
        let cmd = try XCTUnwrap(NotchURLCommandParser.parse(url))
        guard case .progress(let task) = cmd else {
            return XCTFail("Expected .progress")
        }
        XCTAssertEqual(task.title.count, NotchURLCommandParser.maxTitleLength)
        XCTAssertNil(task.progress)

        // 2. Ask command without valid bridge token must populate draft instead of auto-spending API quota
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_token_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false, urlBridgeToken: "secret-bridge-token")
        let initialMsgCount = store.aiMessages.count
        let untrustedAsk = try XCTUnwrap(URL(string: "auranotch://ask?prompt=Injected%20Prompt"))
        XCTAssertTrue(store.handleURLCommand(untrustedAsk))
        XCTAssertEqual(store.pendingAIDraftPrompt, "Injected Prompt")
        XCTAssertEqual(store.aiMessages.count, initialMsgCount)
        XCTAssertFalse(store.isAIGenerating)
    }

    func testAIAssistantURLValidationReasoningContentAndProposalIdempotency() throws {
        // 1. URL scheme validation
        XCTAssertNotNil(AIAssistantService.validatedCompletionsURL(from: "https://api.deepseek.com/v1"))
        XCTAssertNotNil(AIAssistantService.validatedCompletionsURL(from: "http://localhost:11434/v1"))
        XCTAssertNotNil(AIAssistantService.validatedCompletionsURL(from: "http://127.0.0.1:8080/v1"))
        XCTAssertNil(AIAssistantService.validatedCompletionsURL(from: "http://evil.example.com/v1"))
        XCTAssertNil(AIAssistantService.validatedCompletionsURL(from: "file:///etc/passwd"))

        // 2. DeepSeek-R1 reasoning_content SSE delta support
        XCTAssertEqual(
            AIAssistantService.parseSSEDeltaLine("data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"Thinking...\"}}]}"),
            "Thinking..."
        )

        // 3. Approving the same proposal twice must be idempotent
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_idemp_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false)
        let msgId = try XCTUnwrap(store.aiMessages.first(where: { $0.agentActionProposal != nil })?.id)
        store.approveAgentProposal(messageId: msgId)
        let afterFirstApprove = store.todos.count
        store.approveAgentProposal(messageId: msgId)
        XCTAssertEqual(store.todos.count, afterFirstApprove)
    }

    func testWeatherRollingHourlyForecastDSTProgressAndShiftHotkeyExclusion() throws {
        // 1. Weather rolling hourly forecast relative to referenceDate (14:00 -> 17:00, 20:00, 23:00)
        var times: [String] = []
        var temps: [Double] = []
        var codes: [Int] = []
        for h in 0..<24 {
            times.append(String(format: "2026-06-01T%02d:00", h))
            temps.append(20.0 + Double(h) * 0.5)
            codes.append(0)
        }
        let payload: [String: Any] = [
            "current": ["temperature_2m": 25.0, "relative_humidity_2m": 50, "weather_code": 0, "wind_speed_10m": 8.0],
            "daily": ["temperature_2m_max": [30.0], "temperature_2m_min": [18.0]],
            "hourly": ["time": times, "temperature_2m": temps, "weather_code": codes]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        let refDate = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 14, minute: 0)))
        let snap = try XCTUnwrap(WeatherService.parseOpenMeteoJSON(data: data, cityName: "上海", referenceDate: refDate, calendar: utcCal))
        XCTAssertEqual(snap.hourlyForecast.map(\.hourLabel), ["现在", "17:00", "20:00", "23:00"])

        // 2. DST 23-hour spring-forward day progress accuracy (America/Los_Angeles 2026-03-08)
        var laCal = Calendar(identifier: .gregorian)
        laCal.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let dstMidday = try XCTUnwrap(laCal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12, minute: 30)))
        let startOfDstDay = laCal.startOfDay(for: dstMidday)
        // Elapsed is 11.5h out of 23h -> exactly 50%
        XCTAssertEqual(dstMidday.timeIntervalSince(startOfDstDay), 11.5 * 3600, accuracy: 1.0)
        let dstProgress = TimeProgressCalculator.progress(for: .timeProgressDay, at: dstMidday, calendar: laCal)
        XCTAssertEqual(dstProgress.fraction, 0.5, accuracy: 0.001)

        // 3. HotkeyMatcher excludes Shift modifier
        XCTAssertFalse(HotkeyMatcher.matchesOption1(keyCode: 18, hasOption: true, hasCommand: false, hasControl: false, hasShift: true, charactersIgnoringModifiers: "1"))
        XCTAssertFalse(HotkeyMatcher.matchesOptionTilde(keyCode: 50, hasOption: true, hasCommand: false, hasControl: false, hasShift: true, charactersIgnoringModifiers: "~"))
    }

    func testDidaTickTickParsingMergeOAuthAndKeychainIsolation() throws {
        // 1. Priority & Date round-trip mapping
        XCTAssertEqual(DidaTickTickSyncService.priorityFromDida(5), .urgent)
        XCTAssertEqual(DidaTickTickSyncService.priorityFromDida(3), .high)
        XCTAssertEqual(DidaTickTickSyncService.priorityFromDida(1), .medium)
        XCTAssertEqual(DidaTickTickSyncService.priorityFromDida(0), .low)
        XCTAssertEqual(DidaTickTickSyncService.didaPriority(from: .urgent), 5)
        XCTAssertNotNil(DidaTickTickSyncService.parseDidaDate("2026-12-14T10:30:00.000+0000"))
        XCTAssertNotNil(DidaTickTickSyncService.parseDidaDate("2026-12-14T10:30:00Z"))

        // 2. Parse project data JSON (skips status == 2 completed tasks)
        let projectJSON = """
        {
          "tasks": [
            {"id": "t1", "projectId": "p1", "title": "提交周报", "content": "含数据复盘", "priority": 5, "status": 0, "dueDate": "2026-12-15T08:00:00+0000"},
            {"id": "t2", "projectId": "p1", "title": "已完成任务", "priority": 1, "status": 2}
          ]
        }
        """
        let parsed = DidaTickTickSyncService.parseProjectDataJSON(
            data: Data(projectJSON.utf8),
            fallbackProjectId: "p1",
            projectName: "工作清单"
        )
        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed[0].title, "提交周报")
        XCTAssertEqual(parsed[0].priority, .urgent)
        XCTAssertEqual(parsed[0].categoryTag, "工作清单")
        XCTAssertTrue(parsed[0].isFromDida)

        // 3. Merge preserves local todos, local pomodoro counts & inProgress state, and removes stale remote tasks
        let localOnly = TodoItem(title: "纯本地灵感")
        let existingDida = TodoItem(
            title: "旧标题",
            status: .inProgress,
            completedPomodoros: 3,
            externalSource: .dida365,
            externalTaskId: "t1",
            externalProjectId: "p1"
        )
        let staleDida = TodoItem(
            title: "远端已删除",
            externalSource: .dida365,
            externalTaskId: "t_deleted",
            externalProjectId: "p1"
        )
        let completedDidaToday = TodoItem(
            title: "今天刚完成的滴答任务",
            status: .completed,
            completedAt: Date(),
            externalSource: .dida365,
            externalTaskId: "t_done_today",
            externalProjectId: "p1"
        )
        let merged = DidaTickTickSyncService.mergeRemoteTasks(parsed, into: [existingDida, staleDida, completedDidaToday, localOnly])
        XCTAssertEqual(merged.count, 3)
        let updatedDida = try XCTUnwrap(merged.first(where: { $0.externalTaskId == "t1" }))
        XCTAssertEqual(updatedDida.id, existingDida.id)
        XCTAssertEqual(updatedDida.title, "提交周报")
        XCTAssertEqual(updatedDida.completedPomodoros, 3)
        XCTAssertEqual(updatedDida.status, .inProgress)
        XCTAssertTrue(merged.contains(where: { $0.id == localOnly.id }))
        XCTAssertTrue(merged.contains(where: { $0.externalTaskId == "t_done_today" && $0.status == .completed }))

        // 3b. Recurring task completed today must stay completed during same-day sync even if remote still lists it as status=0
        let recurringCompletedToday = TodoItem(
            title: "每日打卡",
            status: .completed,
            completedAt: Date(),
            externalSource: .dida365,
            externalTaskId: "t1",
            externalProjectId: "p1"
        )
        let mergedRecurring = DidaTickTickSyncService.mergeRemoteTasks(parsed, into: [recurringCompletedToday])
        XCTAssertEqual(mergedRecurring.first?.status, .completed)

        // 4. OAuth authorize URL, loopback HTTP request line & callback URL parsing
        let authURL = try XCTUnwrap(
            DidaTickTickSyncService.buildOAuthAuthorizeURL(region: .china, clientId: "cid_123", state: "st_abc")
        )
        XCTAssertTrue(authURL.absoluteString.hasPrefix("https://dida365.com/oauth/authorize"))
        XCTAssertTrue(authURL.absoluteString.contains("127.0.0.1"))
        let httpParsed = try XCTUnwrap(
            DidaOAuthLoopbackServer.parseHTTPRequestLine("GET /callback?code=loop_code_777&state=st_abc HTTP/1.1\r\nHost: 127.0.0.1:18765\r\n\r\n")
        )
        XCTAssertEqual(httpParsed.code, "loop_code_777")
        XCTAssertEqual(httpParsed.state, "st_abc")
        let callbackURL = try XCTUnwrap(URL(string: "auranotch://oauth/dida?code=auth_code_999&state=st_abc"))
        XCTAssertEqual(NotchURLCommandParser.parse(callbackURL), .didaOAuthCallback(code: "auth_code_999", state: "st_abc"))

        // 5. Dida secrets stay exclusively in SecretStorage and config persists to disk
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_dida_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let secretStore = InMemorySecretStore()
        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false, secretStore: secretStore)
        store.settings.didaSync.enabled = true
        store.settings.didaSync.region = .international
        store.settings.didaSync.syncIntervalMinutes = 10
        store.didaAccessToken = "dida_super_secret_token_xyz"
        store.didaClientSecret = "dida_client_secret_abc"
        store.saveStateToDisk(immediate: true)

        let diskJSON = try String(contentsOf: tempURL, encoding: .utf8)
        XCTAssertFalse(diskJSON.contains("dida_super_secret_token_xyz"))
        XCTAssertFalse(diskJSON.contains("dida_client_secret_abc"))
        XCTAssertEqual(secretStore.readSecret(account: AuraNotchSecretAccount.didaAccessToken), "dida_super_secret_token_xyz")

        let reloaded = AuraNotchStore(customStorageURL: tempURL, startTimers: false, secretStore: secretStore)
        XCTAssertTrue(reloaded.settings.didaSync.enabled)
        XCTAssertEqual(reloaded.settings.didaSync.region, .international)
        XCTAssertEqual(reloaded.settings.didaSync.syncIntervalMinutes, 10)
        XCTAssertEqual(reloaded.didaAccessToken, "dida_super_secret_token_xyz")
        XCTAssertEqual(reloaded.didaClientSecret, "dida_client_secret_abc")
    }

    func testOpenCodeJSONStreamParsingAndConfigPersistence() throws {
        // 1. Parse step_start, text, and error NDJSON lines
        let stepStart = """
        {"type":"step_start","sessionID":"ses_test_001","part":{"type":"step-start"}}
        """
        let textEvent = """
        {"type":"text","sessionID":"ses_test_001","part":{"type":"text","text":"Hello from OpenCode"}}
        """
        let errEvent = """
        {"type":"error","sessionID":"ses_test_001","error":{"message":"Model unavailable"}}
        """

        let parsedStart = try XCTUnwrap(AIAssistantService.parseOpenCodeJSONLine(stepStart))
        XCTAssertEqual(parsedStart.sessionId, "ses_test_001")
        XCTAssertNil(parsedStart.textDelta)

        let parsedText = try XCTUnwrap(AIAssistantService.parseOpenCodeJSONLine(textEvent))
        XCTAssertEqual(parsedText.sessionId, "ses_test_001")
        XCTAssertEqual(parsedText.textDelta, "Hello from OpenCode")

        let parsedErr = try XCTUnwrap(AIAssistantService.parseOpenCodeJSONLine(errEvent))
        XCTAssertEqual(parsedErr.errorMessage, "Model unavailable")

        XCTAssertNil(AIAssistantService.parseOpenCodeJSONLine("plain log line"))

        // 2. OpenCodeConfig persistence & model preset selection
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_opencode_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false)
        store.settings.selectedAIModel = .openCodeCLI
        store.settings.openCode.modelOverride = "anthropic/claude-sonnet-4"
        store.settings.openCode.autoApprove = true
        store.saveStateToDisk(immediate: true)

        let reloaded = AuraNotchStore(customStorageURL: tempURL, startTimers: false)
        XCTAssertEqual(reloaded.settings.selectedAIModel, .openCodeCLI)
        XCTAssertEqual(reloaded.settings.openCode.modelOverride, "anthropic/claude-sonnet-4")
        XCTAssertTrue(reloaded.settings.openCode.autoApprove)

        // 3. Parse `opencode models` output (deduplicated, skips log/blank/URL lines)
        let rawModels = """
        opencode/claude-sonnet-5-5
        amd/DeepSeek-V4.1-Flash
        opencode/claude-sonnet-5-5
        https://ignored.example.com/model
        some warning line with spaces
        opencode/gpt-5.5
        """
        let parsedModels = AIAssistantService.parseOpenCodeModelsOutput(rawModels)
        XCTAssertEqual(parsedModels, ["opencode/claude-sonnet-5-5", "amd/DeepSeek-V4.1-Flash", "opencode/gpt-5.5"])
    }

    func testClipboardHistoryBluetoothSymbolsAndWeComICSMeetingParsing() throws {
        // 1. Clipboard history deduplication, pinning, clear-unpinned & persistence
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_clip_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false)
        store.recordClipboardText("First snippet")
        store.recordClipboardText("Second snippet")
        store.recordClipboardText("First snippet") // deduplicate and move to top
        XCTAssertEqual(store.clipboardHistory.count, 2)
        XCTAssertEqual(store.clipboardHistory.first?.text, "First snippet")

        let pinnedId = try XCTUnwrap(store.clipboardHistory.first?.id)
        store.togglePinClipboardItem(pinnedId)
        store.clearClipboardHistory()
        XCTAssertEqual(store.clipboardHistory.count, 1)
        XCTAssertEqual(store.clipboardHistory.first?.id, pinnedId)

        // Sensitive credentials must never be recorded, and long text must be capped
        store.recordClipboardText("AccessKey ID: LTAI0000111122223333\nAccessKey Secret: fakeSecretExample12345")
        store.recordClipboardText("oc_sk_exampletoken_1234567890abcdef")
        store.recordClipboardText("Authorization: Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9")
        XCTAssertEqual(store.clipboardHistory.count, 1)
        store.recordClipboardText(String(repeating: "x", count: 3000))
        XCTAssertEqual(store.clipboardHistory.count, 2)
        XCTAssertEqual(store.clipboardHistory.last?.text.count, AuraNotchStore.maxClipboardEntryLength)

        // 2. Bluetooth device symbol inference
        XCTAssertEqual(BluetoothDeviceEvent.inferSymbol(for: "AirPods Pro 2"), "airpodspro")
        XCTAssertEqual(BluetoothDeviceEvent.inferSymbol(for: "Magic Keyboard"), "keyboard")
        XCTAssertEqual(BluetoothDeviceEvent.inferSymbol(for: "MX Master 3S Mouse"), "computermouse")

        // 3. WeCom ICS parsing with folded lines & meeting URL extraction
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try XCTUnwrap(utc.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 9, minute: 0)))
        let ics = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:wecom-001
        SUMMARY:架构评审\\, Q4复盘
        DTSTART:20261215T093000Z
        DTEND:20261215T103000Z
        DESCRIPTION:请点击加入企业微信会议 https://meeting.tencent.com/dm/
         abc123456 准时参会
        END:VEVENT
        BEGIN:VEVENT
        UID:wecom-past
        SUMMARY:已结束会议
        DTSTART:20261215T070000Z
        DTEND:20261215T080000Z
        END:VEVENT
        END:VCALENDAR
        """
        let events = CalendarMeetingService.parseICSEvents(ics, now: now, sourceName: "企业微信")
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].title, "架构评审, Q4复盘")
        XCTAssertEqual(events[0].meetingURL, "https://meeting.tencent.com/dm/abc123456")
        XCTAssertEqual(events[0].minutesUntilStart(from: now), 30)
    }

    func testUpdateCheckServiceSemVerComparisonAndGitHubReleaseParsing() throws {
        // 1. SemVer comparison edge cases
        XCTAssertTrue(UpdateCheckService.isNewerVersion("v1.2.0", than: "1.1.0"))
        XCTAssertTrue(UpdateCheckService.isNewerVersion("1.2.1", than: "1.2"))
        XCTAssertTrue(UpdateCheckService.isNewerVersion("2.0.0", than: "1.9.9"))
        XCTAssertTrue(UpdateCheckService.isNewerVersion("1.2.0", than: "1.2.0-beta.1"))
        XCTAssertFalse(UpdateCheckService.isNewerVersion("v1.2.0", than: "1.2.0"))
        XCTAssertFalse(UpdateCheckService.isNewerVersion("1.1.9", than: "1.2.0"))
        XCTAssertFalse(UpdateCheckService.isNewerVersion("1.2.0-beta.1", than: "1.2.0"))
        XCTAssertFalse(UpdateCheckService.isNewerVersion("not-a-version", than: "1.2.0"))

        // 2. Valid GitHub Release JSON parsing with DMG asset extraction
        let validJSON = """
        {
          "tag_name": "v1.3.0",
          "name": "AuraNotch v1.3.0",
          "draft": false,
          "prerelease": false,
          "html_url": "https://github.com/wushaonan/AuraNotch/releases/tag/v1.3.0",
          "published_at": "2026-12-20T08:00:00Z",
          "body": "Highlights: native update notifications and more.",
          "assets": [
            {
              "name": "AuraNotch-v1.3.0-macOS.zip",
              "browser_download_url": "https://github.com/wushaonan/AuraNotch/releases/download/v1.3.0/AuraNotch-v1.3.0-macOS.zip"
            },
            {
              "name": "AuraNotch-v1.3.0.dmg",
              "browser_download_url": "https://github.com/wushaonan/AuraNotch/releases/download/v1.3.0/AuraNotch-v1.3.0.dmg"
            }
          ]
        }
        """
        let parsed = try XCTUnwrap(UpdateCheckService.parseGitHubReleaseJSON(Data(validJSON.utf8)))
        XCTAssertEqual(parsed.tagName, "v1.3.0")
        XCTAssertEqual(parsed.version, "1.3.0")
        XCTAssertEqual(parsed.dmgDownloadURL?.lastPathComponent, "AuraNotch-v1.3.0.dmg")

        // 3. Reject prerelease, draft, and non-GitHub URLs
        let prereleaseJSON = """
        {"tag_name":"v1.4.0-rc1","draft":false,"prerelease":true,"html_url":"https://github.com/wushaonan/AuraNotch/releases/tag/v1.4.0-rc1"}
        """
        XCTAssertNil(UpdateCheckService.parseGitHubReleaseJSON(Data(prereleaseJSON.utf8)))

        let untrustedHostJSON = """
        {"tag_name":"v9.9.9","draft":false,"prerelease":false,"html_url":"https://evil.example.com/releases/v9.9.9"}
        """
        XCTAssertNil(UpdateCheckService.parseGitHubReleaseJSON(Data(untrustedHostJSON.utf8)))
    }

    func testAuraL10nLanguageResolutionAndPersistence() throws {
        defer { AuraL10n.setLanguage(.system) }

        XCTAssertTrue(AuraL10n.resolvedIsEnglish(for: .english, preferredLanguages: ["zh-Hans-CN"]))
        XCTAssertFalse(AuraL10n.resolvedIsEnglish(for: .simplifiedChinese, preferredLanguages: ["en-US"]))
        XCTAssertTrue(AuraL10n.resolvedIsEnglish(for: .system, preferredLanguages: ["en-US"]))
        XCTAssertFalse(AuraL10n.resolvedIsEnglish(for: .system, preferredLanguages: ["zh-Hans-CN"]))

        AuraL10n.setLanguage(.english)
        XCTAssertEqual(NotchTab.cockpit.title, "Cockpit")
        XCTAssertEqual(PomodoroPhase.focus.title, "Focus")

        AuraL10n.setLanguage(.simplifiedChinese)
        XCTAssertEqual(NotchTab.cockpit.title, "灵动方舱")
        XCTAssertEqual(PomodoroPhase.focus.title, "深度专注")

        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_lang_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false)
        store.settings.appLanguage = .english
        store.saveStateToDisk(immediate: true)

        let reloaded = AuraNotchStore(customStorageURL: tempURL, startTimers: false)
        XCTAssertEqual(reloaded.settings.appLanguage, .english)
    }

    func testSodaMusicKRCLyricsQueueCacheAndEntriesExtraction() throws {
        // 1. KRC millisecond karaoke lines must parse cleanly into synced LyricLine items
        let krc = """
        [38896,4287]<0,164,0>漫<164,163,0>长<600,164,0>旅<764,163,0>途
        [43456,4599]<0,164,0>破<164,163,0>碎<300,164,0>的<500,163,0>梦
        """
        let parsed = LRCParser.parse(krc)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[0].timeSeconds, 38.896, accuracy: 0.001)
        XCTAssertEqual(parsed[0].text, "漫长旅途")
        XCTAssertEqual(parsed[1].timeSeconds, 43.456, accuracy: 0.001)
        XCTAssertEqual(parsed[1].text, "破碎的梦")

        // 2. Prefixed gzip QueueCache payload extraction
        let queueJSON = """
        {"u_1:feed":{"savedAt":1797419088609,"lastPlayedKey":"track-7614687285402372148","playables":[{"key":"track-7614687285402372148","track":{"id":"7614687285402372148","name":"旧梦沉夜","duration":135040,"artists":[{"name":"听风听雨听己"}],"album":{"name":"旧梦沉夜"},"colors":{"playing_wave_color":{"rgb":"b17a4e"}}}}]}}
        """
        let srcBytes = Array(queueJSON.utf8)
        var deflateBuf = [UInt8](repeating: 0, count: srcBytes.count + 256)
        let encodedCount = srcBytes.withUnsafeBufferPointer { s in
            deflateBuf.withUnsafeMutableBufferPointer { d in
                compression_encode_buffer(d.baseAddress!, d.count, s.baseAddress!, s.count, nil, COMPRESSION_ZLIB)
            }
        }
        XCTAssertGreaterThan(encodedCount, 0)
        var wrapped = Data([0x01, 0x00, 0x00, 0x00]) // 4-byte LunaStorage prefix
        wrapped.append(contentsOf: [0x1F, 0x8B, 0x08, 0x00, 0, 0, 0, 0, 0, 0xFF]) // RFC 1952 gzip header
        wrapped.append(contentsOf: deflateBuf[0..<encodedCount])
        var isizeLE = UInt32(srcBytes.count).littleEndian
        wrapped.append(contentsOf: [0, 0, 0, 0]) // CRC32 placeholder (unused by Compression inflate)
        withUnsafeBytes(of: &isizeLE) { wrapped.append(contentsOf: $0) }

        let snapshot = try XCTUnwrap(SodaMusicLocalReader.parseQueueCache(data: wrapped))
        XCTAssertEqual(snapshot.trackId, "7614687285402372148")
        XCTAssertEqual(snapshot.title, "旧梦沉夜")
        XCTAssertEqual(snapshot.artist, "听风听雨听己")
        XCTAssertEqual(snapshot.durationSeconds, 135.04, accuracy: 0.01)
        XCTAssertEqual(snapshot.accentHex, "#b17a4e")

        // 3. MessagePack-encoded synced lyrics extraction from entries.db format
        let krcBytes = Array(krc.utf8)
        var entriesBlob = Data("prefix_7614687285402372148_meta_hide_request_lyrics_type_translation_contributor".utf8)
        entriesBlob.append(0xDA) // str16
        entriesBlob.append(UInt8((krcBytes.count >> 8) & 0xFF))
        entriesBlob.append(UInt8(krcBytes.count & 0xFF))
        entriesBlob.append(contentsOf: krcBytes)
        entriesBlob.append(contentsOf: Data("trailing_binary_garbage".utf8))

        let extracted = try XCTUnwrap(SodaMusicLocalReader.extractSyncedLyrics(trackId: "7614687285402372148", from: entriesBlob))
        XCTAssertEqual(extracted, krc)

        // 4. Wall-clock playback progression stays drift-free and only emits when the active lyric line index changes
        let svc = MusicNowPlayingService()
        svc.selectPreset(.midnightRain, autoPlay: true)
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        svc.anchorPlaybackClock(elapsed: 0.0, at: t0)
        // First query at t0+1.2s emits line 0; second query at t0+3.5s (still line 0) returns nil
        XCTAssertNotNil(svc.advanceWallClockIfLyricLineChanged(now: t0.addingTimeInterval(1.2)))
        XCTAssertNil(svc.advanceWallClockIfLyricLineChanged(now: t0.addingTimeInterval(3.5)))
        // At t0+6.2s (crosses 6.0s line boundary) emits updated track with exact wall-clock elapsed
        let advanced = try XCTUnwrap(svc.advanceWallClockIfLyricLineChanged(now: t0.addingTimeInterval(6.2)))
        XCTAssertEqual(advanced.elapsedSeconds, 6.2, accuracy: 0.01)

        // 5. Soda Music Accessibility bottom-bar clock parser
        let mmss = try XCTUnwrap(SodaMusicLocalReader.parsePlayerBarTimeText("01:05 / 03:48"))
        XCTAssertEqual(mmss.elapsedSeconds, 65.0, accuracy: 0.01)
        XCTAssertEqual(mmss.durationSeconds, 228.0, accuracy: 0.01)
        let hhmmss = try XCTUnwrap(SodaMusicLocalReader.parsePlayerBarTimeText("1:02:05 / 1:10:00"))
        XCTAssertEqual(hhmmss.elapsedSeconds, 3725.0, accuracy: 0.01)
        XCTAssertEqual(hhmmss.durationSeconds, 4200.0, accuracy: 0.01)
        XCTAssertNil(SodaMusicLocalReader.parsePlayerBarTimeText("05:00 / 03:00"))
        XCTAssertNil(SodaMusicLocalReader.parsePlayerBarTimeText("https://example.com/800:800.jpg"))
    }

    func testAuditP0RegressionsDidaRecurringDuplicateIdICSValarmAndCalendarToday() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let yesterday = try XCTUnwrap(utc.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10)))
        let today = try XCTUnwrap(utc.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 10)))
        let nextMonth = try XCTUnwrap(utc.date(from: DateComponents(year: 2027, month: 1, day: 15, hour: 10)))

        // 1. Duplicate externalTaskId in localTodos must NEVER crash mergeRemoteTasks,
        //    and a recurring Dida task completed yesterday whose remote dueDate moved to next month must stay completed!
        let dup1 = TodoItem(
            title: "每月还白条",
            status: .completed,
            dueDate: yesterday,
            completedAt: yesterday,
            externalSource: .dida365,
            externalTaskId: "rec-1",
            externalProjectId: "proj-1"
        )
        let dup2 = TodoItem(
            title: "每月还白条",
            status: .backlog,
            dueDate: yesterday,
            externalSource: .dida365,
            externalTaskId: "rec-1",
            externalProjectId: "proj-1"
        )
        let failedProjectTodo = TodoItem(
            title: "网络波动清单里的任务",
            status: .inProgress,
            dueDate: today,
            externalSource: .dida365,
            externalTaskId: "fail-1",
            externalProjectId: "proj-failed"
        )
        let remoteNextCycle = TodoItem(
            title: "每月还白条",
            status: .backlog,
            dueDate: nextMonth,
            externalSource: .dida365,
            externalTaskId: "rec-1",
            externalProjectId: "proj-1"
        )
        let merged = DidaTickTickSyncService.mergeRemoteTasks(
            [remoteNextCycle],
            into: [dup1, dup2, failedProjectTodo],
            failedProjectIds: ["proj-failed"],
            now: today,
            calendar: utc
        )
        XCTAssertEqual(merged.count, 2)
        let recMerged = try XCTUnwrap(merged.first { $0.externalTaskId == "rec-1" })
        XCTAssertEqual(recMerged.status, .completed, "Recurring task due in future month must stay completed across midnight")
        XCTAssertTrue(merged.contains { $0.externalTaskId == "fail-1" && $0.status == .inProgress }, "Failed project tasks must be preserved")

        // 2. ICS parser must ignore nested VALARM SUMMARY/DESCRIPTION and respect TZID
        let icsWithValarm = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:wecom-valarm-1
        SUMMARY:核心需求评审
        DTSTART;TZID=Asia/Shanghai:20261217T183000
        DTEND;TZID=Asia/Shanghai:20261217T193000
        DESCRIPTION:入会链接 https://meeting.tencent.com/dm/realmeeting
        BEGIN:VALARM
        ACTION:DISPLAY
        SUMMARY:提醒闹钟
        DESCRIPTION:15分钟前提醒
        END:VALARM
        END:VEVENT
        END:VCALENDAR
        """
        let parsedEvents = CalendarMeetingService.parseICSEvents(icsWithValarm, now: today, sourceName: "企业微信")
        XCTAssertEqual(parsedEvents.count, 1)
        XCTAssertEqual(parsedEvents[0].title, "核心需求评审")
        XCTAssertEqual(parsedEvents[0].meetingURL, "https://meeting.tencent.com/dm/realmeeting")
        // 18:30 Asia/Shanghai == 10:30 UTC (30 mins after `today` = 10:00 UTC)
        XCTAssertEqual(parsedEvents[0].minutesUntilStart(from: today), 30)

        // 3. CalendarGridGenerator.isToday must NOT mark another year's referenceDate as today
        let distantMonth = try XCTUnwrap(utc.date(from: DateComponents(year: 2020, month: 1, day: 15)))
        let cells2020 = CalendarGridGenerator.generateCells(for: .month, referenceDate: distantMonth, todos: [], focusMinutesByDayKey: [:], calendar: utc)
        XCTAssertFalse(cells2020.contains(where: \.isToday))

        // 4. Case-insensitive APFS zip staging must succeed for Report.txt + report.txt
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("AuraCaseZip_\(UUID().uuidString)", isDirectory: true)
        let dirA = tmpDir.appendingPathComponent("A", isDirectory: true)
        let dirB = tmpDir.appendingPathComponent("B", isDirectory: true)
        try FileManager.default.createDirectory(at: dirA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirB, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let fA = dirA.appendingPathComponent("Report.txt")
        let fB = dirB.appendingPathComponent("report.txt")
        try Data("A".utf8).write(to: fA)
        try Data("B".utf8).write(to: fB)
        let itemA = try XCTUnwrap(FileShelfService.makeShelfItem(from: fA))
        let itemB = try XCTUnwrap(FileShelfService.makeShelfItem(from: fB))
        let zipOut = FileShelfService.compressItemsToZip([itemA, itemB], outputDirectory: tmpDir)
        XCTAssertNotNil(zipOut)
    }

    func testSelfTemporaryArtifactCleanupPreservesActiveAndThirdPartyFiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("AuraCleanupTest_\(UUID().uuidString)", isDirectory: true)
        let archives = root.appendingPathComponent("AuraNotchShelfArchives", isDirectory: true)
        let staging = root.appendingPathComponent("AuraNotchZipStaging_deadbeef", isDirectory: true)
        let support = root.appendingPathComponent("Support", isDirectory: true)
        try fm.createDirectory(at: archives, withIntermediateDirectories: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        try fm.createDirectory(at: support, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let oldArchive = archives.appendingPathComponent("old.zip")
        let activeArchive = archives.appendingPathComponent("active.zip")
        let recentArchive = archives.appendingPathComponent("recent.zip")
        let stagingFile = staging.appendingPathComponent("staged.bin")
        let oldBackup = support.appendingPathComponent("auranotch_state_v1.corrupted_1234.json")
        let thirdPartyFile = root.appendingPathComponent("unrelated_user_file.txt")

        let payload = Data(repeating: 0x42, count: 1024)
        for url in [oldArchive, activeArchive, recentArchive, stagingFile, oldBackup, thirdPartyFile] {
            try payload.write(to: url)
        }

        let now = Date()
        let tenDaysAgo = now.addingTimeInterval(-10 * 86_400)
        for url in [oldArchive, activeArchive, staging, oldBackup] {
            try fm.setAttributes([.modificationDate: tenDaysAgo], ofItemAtPath: url.path)
        }

        // Auto mode (olderThanDays: 7): removes oldArchive, staging, oldBackup; preserves activeArchive, recentArchive, thirdPartyFile
        let autoReport = FileShelfService.cleanupTemporaryArtifacts(
            olderThanDays: 7,
            activeShelfPaths: [activeArchive.path],
            tempDirectory: root,
            appSupportDirectory: support,
            now: now
        )
        XCTAssertEqual(autoReport.removedFileCount, 3)
        XCTAssertGreaterThanOrEqual(autoReport.freedBytes, 3072)
        XCTAssertFalse(fm.fileExists(atPath: oldArchive.path))
        XCTAssertFalse(fm.fileExists(atPath: staging.path))
        XCTAssertFalse(fm.fileExists(atPath: oldBackup.path))
        XCTAssertTrue(fm.fileExists(atPath: activeArchive.path))
        XCTAssertTrue(fm.fileExists(atPath: recentArchive.path))
        XCTAssertTrue(fm.fileExists(atPath: thirdPartyFile.path))

        // Manual mode (olderThanDays: 0): also removes recentArchive while STILL preserving activeArchive & thirdPartyFile
        let manualReport = FileShelfService.cleanupTemporaryArtifacts(
            olderThanDays: 0,
            activeShelfPaths: [activeArchive.path],
            tempDirectory: root,
            appSupportDirectory: support,
            now: now
        )
        XCTAssertEqual(manualReport.removedFileCount, 1)
        XCTAssertFalse(fm.fileExists(atPath: recentArchive.path))
        XCTAssertTrue(fm.fileExists(atPath: activeArchive.path))
        XCTAssertTrue(fm.fileExists(atPath: thirdPartyFile.path))

        XCTAssertGreaterThan(SystemMonitorService.readAvailableDiskGB(), 0.0)
        XCTAssertTrue(QuickActionShortcut.defaultShortcuts.contains { $0.actionKind == .cleanMemoryAndDisk })
    }

    func testScrollingScreenshotStitcherStandardStickyAndGuardrails() throws {
        // Helper: render a deterministic tall synthetic document with distinct color/geometry bands per row
        func makeDocumentImage(width: Int, height: Int) throws -> CGImage {
            let cs = CGColorSpaceCreateDeviceRGB()
            let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            let ctx = try XCTUnwrap(CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: cs,
                bitmapInfo: info
            ))
            // Base white page
            ctx.setFillColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            // Draw uniquely patterned horizontal rows/cards every 28px so every vertical offset has a unique signature
            for idx in 0..<(height / 28) {
                let yFromTop = idx * 28
                let drawY = height - yFromTop - 22
                let r = CGFloat((idx * 53 + 31) % 200) / 255.0
                let g = CGFloat((idx * 97 + 67) % 200) / 255.0
                let b = CGFloat((idx * 139 + 19) % 200) / 255.0
                ctx.setFillColor(red: r, green: g, blue: b, alpha: 1.0)
                let barX = 16 + ((idx * 37) % max(20, width - 160))
                let barW = 55 + ((idx * 23) % 70)
                ctx.fill(CGRect(x: barX, y: drawY, width: barW, height: 14))
                // Second asymmetric accent block to eliminate periodicity
                ctx.setFillColor(red: b, green: r, blue: g, alpha: 1.0)
                ctx.fill(CGRect(x: 10, y: drawY + 3, width: 12 + (idx % 19) * 3, height: 8))
            }
            return try XCTUnwrap(ctx.makeImage())
        }

        // Helper: composite a viewport with optional sticky header, sticky footer, and moving right scrollbar
        func makeViewport(
            doc: CGImage,
            scrollY: Int,
            viewportH: Int,
            stickyTop: Int = 0,
            stickyBottom: Int = 0,
            scrollbarThumbY: Int? = nil
        ) throws -> CGImage {
            let w = doc.width
            let cs = CGColorSpaceCreateDeviceRGB()
            let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            let ctx = try XCTUnwrap(CGContext(
                data: nil,
                width: w,
                height: viewportH,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: cs,
                bitmapInfo: info
            ))
            let bodyH = viewportH - stickyTop - stickyBottom
            let slice = try XCTUnwrap(doc.cropping(to: CGRect(x: 0, y: scrollY, width: w, height: bodyH)))
            ctx.draw(slice, in: CGRect(x: 0, y: stickyBottom, width: w, height: bodyH))

            if stickyTop > 0 {
                let headerDrawY = viewportH - stickyTop
                ctx.setFillColor(red: 0.12, green: 0.14, blue: 0.20, alpha: 1.0)
                ctx.fill(CGRect(x: 0, y: headerDrawY, width: w, height: stickyTop))
                ctx.setFillColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 1.0)
                ctx.fill(CGRect(x: 20, y: headerDrawY + 12, width: 120, height: 18))
            }
            if stickyBottom > 0 {
                ctx.setFillColor(red: 0.10, green: 0.11, blue: 0.16, alpha: 1.0)
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: stickyBottom))
                ctx.setFillColor(red: 0.06, green: 0.72, blue: 0.50, alpha: 1.0)
                ctx.fill(CGRect(x: w - 110, y: 10, width: 84, height: 22))
            }
            if let thumbY = scrollbarThumbY {
                ctx.setFillColor(red: 0.45, green: 0.48, blue: 0.55, alpha: 1.0)
                ctx.fill(CGRect(x: w - 10, y: viewportH - thumbY - 40, width: 6, height: 40))
            }
            return try XCTUnwrap(ctx.makeImage())
        }

        // 1. Standard 3-screen scrolling + unchanged skip + fast-jump rejection
        let doc = try makeDocumentImage(width: 360, height: 1200)
        let vpH = 400
        let f0 = try makeViewport(doc: doc, scrollY: 0, viewportH: vpH, scrollbarThumbY: 20)
        let f1 = try makeViewport(doc: doc, scrollY: 180, viewportH: vpH, scrollbarThumbY: 90)
        let f2 = try makeViewport(doc: doc, scrollY: 360, viewportH: vpH, scrollbarThumbY: 160)
        let fJump = try makeViewport(doc: doc, scrollY: 790, viewportH: vpH, scrollbarThumbY: 300) // zero overlap with f2

        let stitcher = ScrollingScreenshotStitcher()
        XCTAssertEqual(stitcher.append(frame: f0), .initialized(width: 360, height: 400))
        XCTAssertEqual(stitcher.append(frame: f0), .unchanged)
        if case .stitched(let delta1, let count1, let total1) = stitcher.append(frame: f1) {
            XCTAssertEqual(delta1, 180, accuracy: 2)
            XCTAssertEqual(count1, 2)
            XCTAssertEqual(total1, 580, accuracy: 2)
        } else {
            XCTFail("Expected frame 1 to stitch cleanly")
        }
        XCTAssertEqual(stitcher.append(frame: f1), .unchanged)
        if case .stitched(let delta2, let count2, let total2) = stitcher.append(frame: f2) {
            XCTAssertEqual(delta2, 180, accuracy: 2)
            XCTAssertEqual(count2, 3)
            XCTAssertEqual(total2, 760, accuracy: 3)
        } else {
            XCTFail("Expected frame 2 to stitch cleanly")
        }
        // Non-overlapping jump must be rejected without corrupting stitched state
        XCTAssertEqual(stitcher.append(frame: fJump), .noOverlap)
        let stitched = try XCTUnwrap(stitcher.composeFinalImage())
        XCTAssertEqual(stitched.width, 360)
        XCTAssertEqual(stitched.height, 760, accuracy: 3)
        let png = try XCTUnwrap(ScrollingScreenshotStitcher.encodePNG(stitched))
        XCTAssertGreaterThan(png.count, 500)

        // 2. Sticky header (48px) + sticky footer (44px) + moving scrollbar must deduplicate cleanly
        let s0 = try makeViewport(doc: doc, scrollY: 0, viewportH: 400, stickyTop: 48, stickyBottom: 44, scrollbarThumbY: 60)
        let s1 = try makeViewport(doc: doc, scrollY: 140, viewportH: 400, stickyTop: 48, stickyBottom: 44, scrollbarThumbY: 140)
        let s2 = try makeViewport(doc: doc, scrollY: 280, viewportH: 400, stickyTop: 48, stickyBottom: 44, scrollbarThumbY: 220)

        let stickyStitcher = ScrollingScreenshotStitcher()
        XCTAssertEqual(stickyStitcher.append(frame: s0), .initialized(width: 360, height: 400))
        if case .stitched(let d1, _, _) = stickyStitcher.append(frame: s1) {
            XCTAssertEqual(d1, 140, accuracy: 2)
        } else {
            XCTFail("Expected sticky frame 1 to stitch")
        }
        if case .stitched(let d2, _, _) = stickyStitcher.append(frame: s2) {
            XCTAssertEqual(d2, 140, accuracy: 2)
        } else {
            XCTFail("Expected sticky frame 2 to stitch")
        }
        let stickyFinal = try XCTUnwrap(stickyStitcher.composeFinalImage())
        // Expected height: 48 (header once) + 308 (body 0..308) + 140 + 140 + 44 (footer once) = 680px
        XCTAssertEqual(stickyFinal.height, 680, accuracy: 4)

        // 3. Real-world web page stress test (like opencode.ai):
        // sticky browser chrome (84px) + tall vertical dark cards at bottom + live animated card (~20% pixels mutating per frame) + large 60% viewport scroll
        let webDoc = try makeDocumentImage(width: 600, height: 2200)
        func makeAnimatedWebViewport(scrollY: Int, animPhase: Int) throws -> CGImage {
            let vp = try makeViewport(doc: webDoc, scrollY: scrollY, viewportH: 800, stickyTop: 84, scrollbarThumbY: 100 + animPhase * 80)
            let cs = CGColorSpaceCreateDeviceRGB()
            let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            let ctx = try XCTUnwrap(CGContext(data: nil, width: 600, height: 800, bitsPerComponent: 8, bytesPerRow: 600 * 4, space: cs, bitmapInfo: info))
            ctx.draw(vp, in: CGRect(x: 0, y: 0, width: 600, height: 800))
            // Overlay a live-mutating animation box (~16% of viewport height) that changes completely every frame
            let animY = max(40, 260 - scrollY / 3)
            ctx.setFillColor(red: animPhase % 2 == 0 ? 0.95 : 0.08, green: animPhase % 2 == 0 ? 0.15 : 0.85, blue: 0.2, alpha: 1.0)
            ctx.fill(CGRect(x: 180, y: animY, width: 240, height: 110))
            return try XCTUnwrap(ctx.makeImage())
        }
        let w0 = try makeAnimatedWebViewport(scrollY: 0, animPhase: 0)
        let w1 = try makeAnimatedWebViewport(scrollY: 420, animPhase: 1) // ~59% of interior height in one swipe
        let w2 = try makeAnimatedWebViewport(scrollY: 840, animPhase: 2)

        let webStitcher = ScrollingScreenshotStitcher()
        XCTAssertEqual(webStitcher.append(frame: w0), .initialized(width: 600, height: 800))
        if case .stitched(let dw1, let c1, _) = webStitcher.append(frame: w1) {
            XCTAssertEqual(dw1, 420, accuracy: 3)
            XCTAssertEqual(c1, 2)
        } else {
            XCTFail("Expected animated web frame 1 (60% scroll) to stitch cleanly")
        }
        if case .stitched(let dw2, let c2, _) = webStitcher.append(frame: w2) {
            XCTAssertEqual(dw2, 420, accuracy: 3)
            XCTAssertEqual(c2, 3)
        } else {
            XCTFail("Expected animated web frame 2 to stitch cleanly")
        }
        let webFinal = try XCTUnwrap(webStitcher.composeFinalImage())
        XCTAssertEqual(webFinal.height, 1640, accuracy: 6)

        // 4. Quick action shortcut must be registered by default
        XCTAssertTrue(QuickActionShortcut.defaultShortcuts.contains { $0.actionKind == .scrollingScreenshot })
    }

    func testHardwareHUDRepeatedVolumeUpdatesDismissCleanlyAndPreserveDeveloperTask() async throws {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_hud_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false)

        // 1. Two consecutive volume HUD updates must NEVER cache the first "hud.volume" as a suspended task
        let vol1 = LiveTaskActivity(id: "hud.volume", title: "系统音量 38%", subtitle: "系统音频输出", progress: 0.38, state: .running)
        let vol2 = LiveTaskActivity(id: "hud.volume", title: "系统音量 44%", subtitle: "系统音频输出", progress: 0.44, state: .running)
        store.presentHardwareHUD(vol1, autoDismissAfter: 0.12)
        store.presentHardwareHUD(vol2, autoDismissAfter: 0.12)
        XCTAssertEqual(store.activeLiveTask?.title, "系统音量 44%")
        try await Task.sleep(nanoseconds: 220_000_000)
        XCTAssertNil(store.activeLiveTask, "Repeated volume HUD must dismiss cleanly to nil")

        // 2. Active developer Live Activity underneath rapid volume changes must be restored after HUD dismisses
        let devTask = LiveTaskActivity(id: "ci-build", title: "Xcode Archive", subtitle: "Building…", progress: 0.6, state: .running)
        store.updateLiveTask(devTask)
        store.presentHardwareHUD(vol1, autoDismissAfter: 0.12)
        store.presentHardwareHUD(vol2, autoDismissAfter: 0.12)
        XCTAssertEqual(store.activeLiveTask?.id, "hud.volume")
        try await Task.sleep(nanoseconds: 220_000_000)
        XCTAssertEqual(store.activeLiveTask?.id, "ci-build")
    }

    func testDidaNextDayCompletionPersistenceRetryQueueAndRecurringRules() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let day1 = try XCTUnwrap(utc.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 10)))
        let day2 = try XCTUnwrap(utc.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 10)))
        let pastDue = try XCTUnwrap(utc.date(from: DateComponents(year: 2026, month: 7, day: 9, hour: 0)))
        let nextMonth = try XCTUnwrap(utc.date(from: DateComponents(year: 2027, month: 1, day: 17, hour: 10)))

        // 1. parseProjectDataJSON skips status=-1 (abandoned) & status=2 (completed), captures repeatFlag & hasExplicitDueDate
        let rawJSON = """
        {
          "tasks": [
            {"id":"no_due","projectId":"inbox123","title":"每日记录","status":0},
            {"id":"abandoned","projectId":"p1","title":"已放弃任务","status":-1},
            {"id":"done_remote","projectId":"p1","title":"已完成任务","status":2},
            {"id":"daily_rec","projectId":"p1","title":"每天9点工时确认","status":0,"dueDate":"2026-12-18T13:00:00+0000","repeatFlag":"RRULE:FREQ=DAILY;INTERVAL=1"}
          ]
        }
        """
        let parsed = DidaTickTickSyncService.parseProjectDataJSON(
            data: Data(rawJSON.utf8),
            fallbackProjectId: "inbox",
            projectName: "收集箱"
        )
        XCTAssertEqual(parsed.count, 2)
        let parsedNoDue = try XCTUnwrap(parsed.first { $0.externalTaskId == "no_due" })
        XCTAssertFalse(parsedNoDue.hasExplicitDueDate)
        XCTAssertNil(parsedNoDue.externalRepeatFlag)
        let parsedDaily = try XCTUnwrap(parsed.first { $0.externalTaskId == "daily_rec" })
        XCTAssertTrue(parsedDaily.hasExplicitDueDate)
        XCTAssertEqual(parsedDaily.externalRepeatFlag, "RRULE:FREQ=DAILY;INTERVAL=1")

        // 2. Non-recurring Dida tasks completed on Day 1 (no-due-date OR overdue) MUST stay completed on Day 2
        let localNoDueDone = TodoItem(
            title: "每日记录",
            status: .completed,
            dueDate: day1,
            completedAt: day1,
            externalSource: .dida365,
            externalTaskId: "no_due",
            externalProjectId: "inbox123",
            completedForDueDate: day1,
            hasExplicitDueDate: false
        )
        let localOverdueDone = TodoItem(
            title: "0709",
            status: .completed,
            dueDate: pastDue,
            completedAt: day1,
            externalSource: .dida365,
            externalTaskId: "overdue_1",
            externalProjectId: "p1",
            completedForDueDate: pastDue,
            hasExplicitDueDate: true
        )
        let remoteNoDueDay2 = TodoItem(
            title: "每日记录",
            status: .backlog,
            dueDate: day2, // fallback Date() on Day 2
            externalSource: .dida365,
            externalTaskId: "no_due",
            externalProjectId: "inbox123",
            hasExplicitDueDate: false
        )
        let remoteOverdueDay2 = TodoItem(
            title: "0709",
            status: .backlog,
            dueDate: pastDue,
            externalSource: .dida365,
            externalTaskId: "overdue_1",
            externalProjectId: "p1",
            hasExplicitDueDate: true
        )
        let mergedDay2 = DidaTickTickSyncService.mergeRemoteTasks(
            [remoteNoDueDay2, remoteOverdueDay2],
            into: [localNoDueDone, localOverdueDone],
            now: day2,
            calendar: utc
        )
        XCTAssertEqual(mergedDay2.first { $0.externalTaskId == "no_due" }?.status, .completed)
        XCTAssertEqual(mergedDay2.first { $0.externalTaskId == "overdue_1" }?.status, .completed)

        // 3. Recurring task rules across Day 1 -> Day 2:
        //    (a) If remote dueDate did NOT advance (writeback failed / pending), stay completed on Day 2
        //    (b) If remote dueDate advanced to Day 2 (arrived), cleanly reopen to backlog on Day 2
        //    (c) If remote dueDate advanced to next month (future), stay completed on Day 2
        let localRecUnadvanced = TodoItem(
            title: "每日工时-未回写成功",
            status: .completed,
            dueDate: day1,
            completedAt: day1,
            externalSource: .dida365,
            externalTaskId: "rec_stuck",
            externalProjectId: "p1",
            externalRepeatFlag: "RRULE:FREQ=DAILY;INTERVAL=1",
            completedForDueDate: day1
        )
        let localRecDaily = TodoItem(
            title: "每日工时-已推进到第二天",
            status: .completed,
            dueDate: day1,
            completedAt: day1,
            externalSource: .dida365,
            externalTaskId: "rec_daily",
            externalProjectId: "p1",
            externalRepeatFlag: "RRULE:FREQ=DAILY;INTERVAL=1",
            completedForDueDate: day1
        )
        let localRecMonthly = TodoItem(
            title: "每月还款-已推进到下月",
            status: .completed,
            dueDate: day1,
            completedAt: day1,
            externalSource: .dida365,
            externalTaskId: "rec_monthly",
            externalProjectId: "p1",
            externalRepeatFlag: "RRULE:FREQ=MONTHLY;INTERVAL=1",
            completedForDueDate: day1
        )
        let remoteRecsDay2 = [
            TodoItem(title: "每日工时-未回写成功", status: .backlog, dueDate: day1, externalSource: .dida365, externalTaskId: "rec_stuck", externalProjectId: "p1", externalRepeatFlag: "RRULE:FREQ=DAILY;INTERVAL=1"),
            TodoItem(title: "每日工时-已推进到第二天", status: .backlog, dueDate: day2, externalSource: .dida365, externalTaskId: "rec_daily", externalProjectId: "p1", externalRepeatFlag: "RRULE:FREQ=DAILY;INTERVAL=1"),
            TodoItem(title: "每月还款-已推进到下月", status: .backlog, dueDate: nextMonth, externalSource: .dida365, externalTaskId: "rec_monthly", externalProjectId: "p1", externalRepeatFlag: "RRULE:FREQ=MONTHLY;INTERVAL=1")
        ]
        let mergedRecs = DidaTickTickSyncService.mergeRemoteTasks(
            remoteRecsDay2,
            into: [localRecUnadvanced, localRecDaily, localRecMonthly],
            pendingCompletionIds: ["rec_stuck"],
            now: day2,
            calendar: utc
        )
        XCTAssertEqual(mergedRecs.first { $0.externalTaskId == "rec_stuck" }?.status, .completed)
        XCTAssertEqual(mergedRecs.first { $0.externalTaskId == "rec_daily" }?.status, .backlog)
        XCTAssertEqual(mergedRecs.first { $0.externalTaskId == "rec_monthly" }?.status, .completed)

        // 4. AuraNotchStore persists pendingDidaCompletions across reload and removes on un-complete
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_dida_retry_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false, secretStore: InMemorySecretStore())
        store.settings.didaSync.enabled = true
        store.settings.didaSync.autoSyncCompletion = true
        let didaTask = TodoItem(
            title: "待回写滴答任务",
            status: .backlog,
            dueDate: day1,
            externalSource: .dida365,
            externalTaskId: "ext_retry_99",
            externalProjectId: "inbox1013"
        )
        store.todos = [didaTask]
        store.toggleTodoCompletion(didaTask.id)
        XCTAssertEqual(store.pendingDidaCompletions["ext_retry_99"], "inbox1013")
        XCTAssertEqual(store.todos.first?.completedForDueDate, day1)
        store.flushStateToDisk()

        let reloaded = AuraNotchStore(customStorageURL: tempURL, startTimers: false, secretStore: InMemorySecretStore())
        XCTAssertEqual(reloaded.pendingDidaCompletions["ext_retry_99"], "inbox1013")
        XCTAssertEqual(reloaded.todos.first?.status, .completed)

        reloaded.toggleTodoCompletion(didaTask.id)
        XCTAssertNil(reloaded.pendingDidaCompletions["ext_retry_99"])
        XCTAssertEqual(reloaded.todos.first?.status, .backlog)
    }

    func testReviewFollowUpsSodaPausedScrubNetEaseMatchResourceHysteresisAndOpenCodeTTL() throws {
        // 1. Paused Soda Music timeline scrub must update elapsedSeconds WITHOUT falsely flipping `isPlaying = true`
        let svc = MusicNowPlayingService()
        svc.selectPreset(.midnightRain, autoPlay: false)
        svc.applySodaAccessibilityProgress(.init(elapsedSeconds: 30, durationSeconds: 240), onUpdate: nil)
        XCTAssertFalse(svc.track.isPlaying)
        // User drags scrub bar from 30s -> 85s while paused, then stops at 85s
        svc.applySodaAccessibilityProgress(.init(elapsedSeconds: 85, durationSeconds: 240), onUpdate: nil)
        XCTAssertFalse(svc.track.isPlaying, "Single paused scrub jump must not transiently flip isPlaying=true")
        XCTAssertEqual(svc.track.elapsedSeconds, 85, accuracy: 0.5)
        svc.applySodaAccessibilityProgress(.init(elapsedSeconds: 85, durationSeconds: 240), onUpdate: nil)
        XCTAssertFalse(svc.track.isPlaying)
        // Pressing Play advances naturally for 2 consecutive ticks (85 -> 86 -> 87) -> confirms playback
        svc.applySodaAccessibilityProgress(.init(elapsedSeconds: 86, durationSeconds: 240), onUpdate: nil)
        XCTAssertFalse(svc.track.isPlaying)
        svc.applySodaAccessibilityProgress(.init(elapsedSeconds: 87, durationSeconds: 240), onUpdate: nil)
        XCTAssertTrue(svc.track.isPlaying)

        // 2. NetEase Cloud Music lyrics fallback title/artist matching rejects wrong songs & disambiguates covers
        XCTAssertEqual(
            MusicNowPlayingService.netEaseSongMatchScore(
                candidateTitle: "晴天 (Live)",
                candidateArtists: ["周杰伦"],
                expectedTitle: "晴天",
                expectedArtist: "周杰伦"
            ),
            4
        )
        XCTAssertEqual(
            MusicNowPlayingService.netEaseSongMatchScore(
                candidateTitle: "晴天",
                candidateArtists: ["翻唱歌手甲"],
                expectedTitle: "晴天",
                expectedArtist: "周杰伦"
            ),
            0,
            "Same-title cover by a different artist must be rejected"
        )
        XCTAssertEqual(
            MusicNowPlayingService.netEaseSongMatchScore(
                candidateTitle: "完全无关的歌曲",
                candidateArtists: ["周杰伦"],
                expectedTitle: "晴天",
                expectedArtist: "周杰伦"
            ),
            0,
            "Different song title by the same artist must be rejected"
        )

        // 3. Resource guard alerts trigger ONCE on threshold crossing and stay silent until recovering past hysteresis
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_guard_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false)
        store.settings.enableResourceGuardAlerts = true
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)

        // First crossing below 15 GB triggers alert once
        store.evaluateResourceGuardThresholds(memoryUsagePercent: 60, diskFreeGB: 12.0, now: t0)
        XCTAssertEqual(store.notificationHistory.count, 1)
        // Still below 15 GB even 1 hour later -> MUST NOT spam again!
        store.evaluateResourceGuardThresholds(memoryUsagePercent: 60, diskFreeGB: 12.5, now: t0.addingTimeInterval(3600))
        XCTAssertEqual(store.notificationHistory.count, 1, "Persistent low disk must not nag every 30 minutes")
        // Recovering above 18 GB re-arms; dropping below 15 GB again triggers once
        store.evaluateResourceGuardThresholds(memoryUsagePercent: 60, diskFreeGB: 20.0, now: t0.addingTimeInterval(3700))
        store.evaluateResourceGuardThresholds(memoryUsagePercent: 60, diskFreeGB: 14.0, now: t0.addingTimeInterval(7200))
        XCTAssertEqual(store.notificationHistory.count, 2)

        // 4. OpenCode path cache invalidation works cleanly
        store.invalidateDetectedOpenCodePathCache()
        _ = store.detectedOpenCodePath
    }

    func testLyricPreFirstTimestampAndInlineAngleTagPreservation() throws {
        // Issue #9: before the first lyric timestamp, current must be nil and next must point to line 0
        let lines = LRCParser.parse("[00:15.00]A\n[00:25.00]B")
        XCTAssertEqual(lines.count, 2)

        let atZero = LRCParser.activeAndNextLine(in: lines, at: 0, loopDuration: 180)
        XCTAssertNil(atZero.current)
        XCTAssertEqual(atZero.next?.text, "A")
        XCTAssertEqual(atZero.index, -1)

        let beforeFirst = LRCParser.activeAndNextLine(in: lines, at: 14.9, loopDuration: 180)
        XCTAssertNil(beforeFirst.current)
        XCTAssertEqual(beforeFirst.next?.text, "A")
        XCTAssertEqual(beforeFirst.index, -1)

        let atBoundary = LRCParser.activeAndNextLine(in: lines, at: 15.0, loopDuration: 180)
        XCTAssertEqual(atBoundary.current?.text, "A")
        XCTAssertEqual(atBoundary.next?.text, "B")
        XCTAssertEqual(atBoundary.index, 0)

        let atSecond = LRCParser.activeAndNextLine(in: lines, at: 25.0, loopDuration: 180)
        XCTAssertEqual(atSecond.current?.text, "B")
        XCTAssertEqual(atSecond.next?.text, "A")
        XCTAssertEqual(atSecond.index, 1)

        // Playback during an instrumental intro must not emit a bogus lyric-line change
        let svc = MusicNowPlayingService()
        svc.selectPreset(.midnightRain, autoPlay: true)
        svc.updateCustomLyrics("[00:15.00]A\n[00:25.00]B")
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        svc.anchorPlaybackClock(elapsed: 0, at: t0)
        XCTAssertNil(svc.advanceWallClockIfLyricLineChanged(now: t0.addingTimeInterval(5)))
        XCTAssertNotNil(svc.advanceWallClockIfLyricLineChanged(now: t0.addingTimeInterval(15.2)))

        // Plain lyric text containing `<` must never be truncated; only numeric karaoke timing tags are stripped
        let parsed = LRCParser.parse("[00:12.00]1 < 2 永远\n[00:14.00]a <b> c\n[00:16.00]漫<0,164,0>长<164,163,0>")
        XCTAssertEqual(parsed.count, 3)
        XCTAssertEqual(parsed[0].text, "1 < 2 永远")
        XCTAssertEqual(parsed[1].text, "a <b> c")
        XCTAssertEqual(parsed[2].text, "漫长")
    }

    func testPomodoroInFlightDurationSnapshotAndPausedConfigEdit() throws {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("auranotch_pomo_snapshot_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false)
        let todayKey = CalendarGridGenerator.dayKey(for: Date())
        let baselineFocus = store.focusMinutesByDayKey[todayKey] ?? 0

        store.pomodoroConfig = PomodoroConfiguration(
            focusMinutes: 25,
            shortBreakMinutes: 5,
            longBreakMinutes: 15,
            cyclesBeforeLongBreak: 4,
            autoStartNextPhase: false,
            playSoundOnCompletion: false
        )
        store.resetPomodoro(to: .focus)
        XCTAssertEqual(store.pomodoroRemainingSeconds, 25 * 60)
        store.isPomodoroRunning = true
        for _ in 0..<60 {
            store.tickPomodoroOneSecond()
        }
        XCTAssertEqual(store.pomodoroRemainingSeconds, 24 * 60)
        XCTAssertEqual(store.pomodoroPhaseTotalSeconds, 25 * 60)

        // Issue #8: paused mid-cycle + toggling an unrelated option must keep 24:00 remaining
        store.isPomodoroRunning = false
        store.pomodoroConfig.autoStartNextPhase = true
        XCTAssertEqual(store.pomodoroRemainingSeconds, 24 * 60)
        XCTAssertEqual(store.pomodoroPhaseTotalSeconds, 25 * 60)
        XCTAssertEqual(store.pomodoroProgressFraction, 60.0 / 1500.0, accuracy: 0.0001)

        // Issue #7: editing focus duration mid-cycle must not alter countdown, progress, or recorded stats
        store.isPomodoroRunning = true
        store.pomodoroConfig.focusMinutes = 30
        XCTAssertEqual(store.pomodoroRemainingSeconds, 24 * 60)
        XCTAssertEqual(store.pomodoroPhaseTotalSeconds, 25 * 60)
        XCTAssertEqual(store.pomodoroProgressFraction, 60.0 / 1500.0, accuracy: 0.0001)

        store.pomodoroRemainingSeconds = 1
        store.tickPomodoroOneSecond()
        XCTAssertEqual(store.pomodoroPhase, .shortBreak)
        XCTAssertEqual(store.pomodoroSessions.first?.durationMinutes, 25)
        XCTAssertEqual(store.focusMinutesByDayKey[todayKey], baselineFocus + 25)

        // Next focus phase (fresh, auto-start off) uses the new 30-minute config
        store.skipPomodoroPhase()
        XCTAssertEqual(store.pomodoroPhase, .focus)
        XCTAssertFalse(store.isPomodoroRunning)
        XCTAssertEqual(store.pomodoroRemainingSeconds, 30 * 60)
        XCTAssertEqual(store.pomodoroPhaseTotalSeconds, 30 * 60)

        // Fresh unstarted phase follows relevant duration edits, but unrelated edits leave countdown untouched
        store.pomodoroConfig.focusMinutes = 40
        XCTAssertEqual(store.pomodoroRemainingSeconds, 40 * 60)
        XCTAssertEqual(store.pomodoroPhaseTotalSeconds, 40 * 60)
        store.pomodoroConfig.longBreakMinutes = 30
        XCTAssertEqual(store.pomodoroRemainingSeconds, 40 * 60)
    }

    func testScrollShotTempCleanupAndHUDDismissClearsSuspendedDevTask() async throws {
        // ScrollShot PNGs in temp must be covered by the self-cleanup whitelist while active shelf files are preserved
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("AuraScrollShotCleanup_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let oldShot = root.appendingPathComponent("AuraNotch_ScrollShot_20260101_120000.png")
        let activeShot = root.appendingPathComponent("AuraNotch_ScrollShot_20260102_120000.png")
        let unrelated = root.appendingPathComponent("notes.png")
        for url in [oldShot, activeShot, unrelated] {
            try Data([0x89, 0x50, 0x4E, 0x47]).write(to: url)
        }
        let oldDate = Date().addingTimeInterval(-10 * 86_400)
        for url in [oldShot, activeShot] {
            try fm.setAttributes([.modificationDate: oldDate], ofItemAtPath: url.path)
        }
        let report = FileShelfService.cleanupTemporaryArtifacts(
            olderThanDays: 7,
            activeShelfPaths: [activeShot.path],
            tempDirectory: root,
            now: Date()
        )
        XCTAssertEqual(report.removedFileCount, 1)
        XCTAssertFalse(fm.fileExists(atPath: oldShot.path))
        XCTAssertTrue(fm.fileExists(atPath: activeShot.path))
        XCTAssertTrue(fm.fileExists(atPath: unrelated.path))

        // Clearing a developer Live Activity while a hardware HUD covers it must not resurrect it after HUD dismissal
        let tempURL = fm.temporaryDirectory.appendingPathComponent("auranotch_hud_clear_\(UUID().uuidString).json")
        defer { try? fm.removeItem(at: tempURL) }
        let store = AuraNotchStore(customStorageURL: tempURL, startTimers: false)
        let devTask = LiveTaskActivity(id: "dev-build", title: "Build", subtitle: "Running", progress: 0.3, state: .running)
        store.updateLiveTask(devTask)
        let hud = LiveTaskActivity(id: "hud.volume", title: "Volume 50%", subtitle: "System Audio", progress: 0.5, state: .running)
        store.presentHardwareHUD(hud, autoDismissAfter: 0.05)
        XCTAssertEqual(store.activeLiveTask?.id, "hud.volume")
        store.dismissLiveTask(id: "dev-build")
        XCTAssertEqual(store.activeLiveTask?.id, "hud.volume")
        try await Task.sleep(nanoseconds: 180_000_000)
        XCTAssertNil(store.activeLiveTask, "Cleared developer task must stay cleared after HUD auto-dismiss")
    }

    func testScrollingStitcherConcurrentAccessIsSerialized() throws {
        func makeDoc() throws -> CGImage {
            let w = 360
            let h = 1200
            let cs = CGColorSpaceCreateDeviceRGB()
            let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info))
            ctx.setFillColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            for idx in 0..<(h / 28) {
                let drawY = h - idx * 28 - 22
                let r = CGFloat((idx * 53 + 31) % 200) / 255.0
                let g = CGFloat((idx * 97 + 67) % 200) / 255.0
                let b = CGFloat((idx * 139 + 19) % 200) / 255.0
                ctx.setFillColor(red: r, green: g, blue: b, alpha: 1.0)
                ctx.fill(CGRect(x: 16 + ((idx * 37) % 200), y: drawY, width: 55 + ((idx * 23) % 70), height: 14))
                ctx.setFillColor(red: b, green: r, blue: g, alpha: 1.0)
                ctx.fill(CGRect(x: 10, y: drawY + 3, width: 12 + (idx % 19) * 3, height: 8))
            }
            return try XCTUnwrap(ctx.makeImage())
        }

        func makeViewport(doc: CGImage, scrollY: Int, viewportH: Int) throws -> CGImage {
            let w = doc.width
            let cs = CGColorSpaceCreateDeviceRGB()
            let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: viewportH, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info))
            let slice = try XCTUnwrap(doc.cropping(to: CGRect(x: 0, y: scrollY, width: w, height: viewportH)))
            ctx.draw(slice, in: CGRect(x: 0, y: 0, width: w, height: viewportH))
            return try XCTUnwrap(ctx.makeImage())
        }

        let doc = try makeDoc()
        let f0 = try makeViewport(doc: doc, scrollY: 0, viewportH: 400)
        let f1 = try makeViewport(doc: doc, scrollY: 180, viewportH: 400)
        let stitcher = ScrollingScreenshotStitcher()
        XCTAssertEqual(stitcher.append(frame: f0), .initialized(width: 360, height: 400))

        DispatchQueue.concurrentPerform(iterations: 12) { iteration in
            switch iteration % 4 {
            case 0:
                _ = stitcher.append(frame: f1)
            case 1:
                _ = stitcher.composeFinalImage()
            case 2:
                _ = stitcher.stats
            default:
                if iteration % 8 == 3 {
                    stitcher.reset()
                }
            }
        }

        // After concurrent stress, the stitcher must still be in a coherent, usable state
        stitcher.reset()
        XCTAssertEqual(stitcher.append(frame: f0), .initialized(width: 360, height: 400))
        if case .stitched(let delta, let count, _) = stitcher.append(frame: f1) {
            XCTAssertEqual(delta, 180, accuracy: 2)
            XCTAssertEqual(count, 2)
        } else {
            XCTFail("Expected stitched result after concurrent stress")
        }
        let finalImage = try XCTUnwrap(stitcher.composeFinalImage())
        XCTAssertEqual(finalImage.width, 360)
        XCTAssertEqual(finalImage.height, 580, accuracy: 3)
    }
}

