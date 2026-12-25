import Foundation
import Testing
@testable import PrismWire

@Suite("PrismWire JSON Contract Tests")
struct PrismWireTests {
    @Test("Decodes CoreEvent variants from Rust camelCase JSON")
    func decodesCoreEvents() throws {
        let decoder = JSONDecoder()

        let progressJSON = """
        {
          "type": "progress",
          "payload": [
            {
              "id": "job-1",
              "status": "downloading",
              "downloaded": 1048576,
              "size": 4194304,
              "speed": 524288,
              "etaSecs": 6,
              "connections": 8,
              "detail": null
            }
          ]
        }
        """
        let ev1 = try decoder.decode(CoreEvent.self, from: Data(progressJSON.utf8))
        guard case .progress(let list) = ev1, list.count == 1 else {
            Issue.record("Expected progress event")
            return
        }
        #expect(list[0].id == "job-1")
        #expect(list[0].speed == 524_288)
        #expect(list[0].connections == 8)

        let queueFinishedJSON = """
        {
          "type": "queueFinished",
          "payload": { "queue_id": "main", "name": "Main queue" }
        }
        """
        let ev2 = try decoder.decode(CoreEvent.self, from: Data(queueFinishedJSON.utf8))
        #expect(ev2 == .queueFinished(queueId: "main", name: "Main queue"))

        let showMainJSON = #"{"type":"showMain"}"#
        let ev3 = try decoder.decode(CoreEvent.self, from: Data(showMainJSON.utf8))
        #expect(ev3 == .showMain)
    }

    @Test("Round-trips PostAction, StartMode, and MediaRequest")
    func roundTripsTaggedEnums() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let action = PostAction.command("pmset displaysleepnow")
        let data = try encoder.encode(action)
        let decodedAction = try decoder.decode(PostAction.self, from: data)
        #expect(decodedAction == action)

        let mode = StartMode.queue("huggingface")
        let modeData = try encoder.encode(mode)
        let decodedMode = try decoder.decode(StartMode.self, from: modeData)
        #expect(decodedMode == mode)

        let shrink = MediaRequest.shrink(paths: ["/tmp/demo.mp4"], targetBytes: 20_000_000, label: "Discord")
        let shrinkData = try encoder.encode(shrink)
        let decodedShrink = try decoder.decode(MediaRequest.self, from: shrinkData)
        #expect(decodedShrink == shrink)
    }

    @Test("Formats bytes, speeds, and ETA cleanly")
    func formattingHelpers() {
        #expect(PrismFormat.bytes(0) == "0 B")
        #expect(PrismFormat.bytes(1_048_576) == "1.00 MB")
        #expect(PrismFormat.speed(2_097_152) == "2.00 MB/s")
        #expect(PrismFormat.eta(65) == "1 分 5 秒")
    }
}
