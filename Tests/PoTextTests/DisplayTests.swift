import UIKit
import Testing
@testable import PoText

@MainActor
@Suite struct DisplayTests {
    private func makeLabel(_ text: PoText, width: CGFloat = 210) -> PoLabel {
        let label = PoLabel(text, frame: CGRect(x: 0, y: 0, width: width, height: 60))
        label.displaysAsynchronously = false
        label.layoutIfNeeded()
        return label
    }

    @Test func oldPixelsKeepTheirActionsUntilCommit() throws {
        let label = makeLabel(PoText("First").action("a"))
        let point = CGPoint(x: 5, y: 30)
        #expect(label.hitTestText(at: point)?.action == "a")
        label.displaysAsynchronously = true
        label.text = PoText("Second").action("b")
        label.layoutIfNeeded()
        #expect(label.hitTestText(at: point)?.action == "a")
        label.displaysAsynchronously = false
        label.layoutIfNeeded()
        #expect(label.hitTestText(at: point)?.action == "b")
        label.text = PoText()
        #expect(label.hitTestText(at: point) == nil)
        #expect(label.snapshot == nil)
    }

    @Test func longPressSuppressesTapAndMovementCancels() {
        let label = makeLabel(PoText("Read").action("read"))
        var events = [String]()
        label.onTap("read") { events.append($0.selectedString) }
        label.onLongPress("read") { _ in events.append("long") }
        func begin() {
            #expect(label.interaction.begin(CGPoint(x: 6, y: 30), label: label, snapshot: label.snapshot))
        }
        begin()
        label.interaction.fireLongPress()
        label.interaction.end()
        begin()
        label.interaction.move(CGPoint(x: 40, y: 30))
        label.interaction.end()
        begin()
        label.interaction.end()
        #expect(events == ["long", "Read"])
    }

    @Test func hostedControlAndTokenAreDisjoint() throws {
        let toggle = UISwitch()
        toggle.sizeToFit()
        let text = PoText {
            PoText.attachment(id: "switch", size: toggle.bounds.size)
            "Message with a very long suffix that will disappear"
        }
        let label = makeLabel(text)
        label.registerAttachment("switch") { toggle }
        label.configuration.truncation = .tail(PoText("more").action("expand"))
        label.layoutIfNeeded()
        let snapshot = try #require(label.snapshot)
        let token = try #require(snapshot.layout.rects(for: 0..<4, in: .token).first)
        #expect(toggle.superview === label)
        #expect(toggle.frame.maxX <= token.minX + 0.01)
        let point = CGPoint(x: token.midX, y: token.midY + snapshot.origin.y)
        #expect(label.hitTestText(at: point)?.action == "expand")
        label.bounds.size.width = 50
        label.layoutIfNeeded()
        #expect(toggle.superview == nil)
        label.bounds.size.width = 210
        label.layoutIfNeeded()
        #expect(toggle.superview === label)
        label.clearsBeforeDisplay = true
        label.text = PoText("Other")
        #expect(toggle.superview == nil)
    }

    @Test func rapidChangesCommitLatestRequest() async throws {
        let label = makeLabel(PoText("old"))
        label.displaysAsynchronously = true
        for index in 0..<30 {
            label.text = PoText("item \(index)")
            label.layoutIfNeeded()
        }
        for _ in 0..<200 {
            if label.displayedLayout?.text.string == "item 29" { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(label.displayedLayout?.text.string == "item 29")
    }

    @Test func prelayoutReflowsFromOriginalText() async throws {
        let text = PoText(String(repeating: "中文ABC", count: 20))
        let layout = try await PoText.layout(text, width: 120, lineLimit: 1)
        let label = makeLabel(PoText(), width: 120)
        label.display(layout)
        label.layoutIfNeeded()
        let before = try #require(label.displayedLayout?.lines.first?.displayRange)
        label.bounds.size.width = 280
        label.layoutIfNeeded()
        let after = try #require(label.displayedLayout?.lines.first?.displayRange)
        #expect(before.count < after.count)
        #expect(label.text.string == text.string)
    }

    @Test func restylingReusesGlyphPositionsAndChangesPixels() throws {
        let label = makeLabel(PoText("MMMM").foregroundColor(.red))
        let first = try #require(label.snapshot)
        label.text = label.text.foregroundColor(.blue)
        label.layoutIfNeeded()
        let second = try #require(label.snapshot)
        #expect(first.layout.lines.first?.fragments.first?.positions == second.layout.lines.first?.fragments.first?.positions)
        #expect(first.image.pngData() != second.image.pngData())
        #expect(label.sizeThatFits(label.bounds.size) == first.layout.size)
    }

    @Test func cancellationAndConcurrentRendering() async throws {
        let layout = try await PoText.layout(PoText("PoText ✅"), width: 200)
        let images = try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0..<12 { group.addTask { try await layout.render()?.cgImage != nil } }
            var count = 0
            for try await success in group where success { count += 1 }
            return count
        }
        #expect(images == 12)
        let task = Task { try await layout.render() }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
