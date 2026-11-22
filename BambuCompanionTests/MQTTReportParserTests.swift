import XCTest
import Network
import AppKit
@testable import BambuCompanion

@MainActor
final class VideoPresentationTests: XCTestCase {
    func testInitialVideoFailureStaysCompactUntilFirstFrame() {
        let state = VideoStreamState()

        XCTAssertFalse(state.prefersCompactStatus)
        state.setErrorMessage("Camera unavailable")
        XCTAssertTrue(state.prefersCompactStatus)

        state.reset(keepingPreview: true)
        state.setErrorMessage(nil)
        XCTAssertTrue(state.prefersCompactStatus)

        state.setHasVideo()
        XCTAssertTrue(state.hasVideo)
        XCTAssertFalse(state.prefersCompactStatus)
    }

    func testEstablishedVideoKeepsItsSizeAcrossRetriesUntilTheSourceChanges() {
        let state = VideoStreamState()

        state.setHasVideo()
        state.setErrorMessage("The stream stopped")
        XCTAssertFalse(state.hasVideo)
        XCTAssertFalse(state.prefersCompactStatus)

        state.reset(keepingPreview: true)
        state.setErrorMessage("Still reconnecting")
        XCTAssertFalse(state.prefersCompactStatus)

        state.reset()
        state.setErrorMessage("New camera unavailable")
        XCTAssertTrue(state.prefersCompactStatus)
    }

    func testFullScreenLayoutDoesNotResizeLayerReturnedToPreview() {
        let preview = VideoLayerHostView(frame: NSRect(x: 0, y: 0, width: 340, height: 191))
        let fullScreenHost = FullScreenVideoHostView(frame: NSRect(x: 0, y: 0, width: 1920, height: 1080))
        fullScreenHost.attach(displayLayer: preview.displayLayer)
        fullScreenHost.layout()

        preview.attachDisplayLayer()
        fullScreenHost.frame.size = NSSize(width: 960, height: 540)
        fullScreenHost.layout()

        XCTAssertTrue(preview.displayLayer.superlayer === preview.layer)
        XCTAssertEqual(preview.displayLayer.frame, preview.bounds)
        XCTAssertEqual(preview.displayLayer.videoGravity, .resizeAspectFill)
    }

    func testFullScreenLayoutResizesLayerWhileAttached() {
        let preview = VideoLayerHostView(frame: NSRect(x: 0, y: 0, width: 340, height: 191))
        let fullScreenHost = FullScreenVideoHostView(frame: NSRect(x: 0, y: 0, width: 1920, height: 1080))
        fullScreenHost.attach(displayLayer: preview.displayLayer)

        fullScreenHost.frame.size = NSSize(width: 1280, height: 720)
        fullScreenHost.layout()

        XCTAssertTrue(preview.displayLayer.superlayer === fullScreenHost.layer)
        XCTAssertEqual(preview.displayLayer.frame, fullScreenHost.bounds)
        XCTAssertEqual(preview.displayLayer.videoGravity, .resizeAspect)
    }

    func testFullScreenDetachRemovesLayerBeforeReturningToPreview() {
        let preview = VideoLayerHostView(frame: NSRect(x: 0, y: 0, width: 340, height: 191))
        let fullScreenHost = FullScreenVideoHostView(frame: NSRect(x: 0, y: 0, width: 1920, height: 1080))
        fullScreenHost.attach(displayLayer: preview.displayLayer)

        fullScreenHost.detachDisplayLayer()
        XCTAssertNil(preview.displayLayer.superlayer)
        preview.attachDisplayLayer()
        fullScreenHost.frame.size = NSSize(width: 960, height: 540)
        fullScreenHost.layout()

        XCTAssertTrue(preview.displayLayer.superlayer === preview.layer)
        XCTAssertEqual(preview.displayLayer.frame, preview.bounds)
    }

    func testFullScreenDetachPreservesLayerAlreadyReturnedToPreview() {
        let preview = VideoLayerHostView(frame: NSRect(x: 0, y: 0, width: 340, height: 191))
        let fullScreenHost = FullScreenVideoHostView(frame: NSRect(x: 0, y: 0, width: 1920, height: 1080))
        fullScreenHost.attach(displayLayer: preview.displayLayer)
        preview.attachDisplayLayer()

        fullScreenHost.detachDisplayLayer()
        fullScreenHost.detachDisplayLayer()
        fullScreenHost.frame.size = NSSize(width: 960, height: 540)
        fullScreenHost.layout()

        XCTAssertTrue(preview.displayLayer.superlayer === preview.layer)
        XCTAssertEqual(preview.displayLayer.frame, preview.bounds)
    }
}

final class MQTTReportParserTests: XCTestCase {
    func testVideoConnectionRefusedGetsActionableMessage() {
        let error = NWError.posix(.ECONNREFUSED)

        XCTAssertTrue(VideoConnectionErrorPresentation.isConnectionRefused(error))
        XCTAssertTrue(
            VideoConnectionErrorPresentation.message(for: error)
                .contains("LAN Only Liveview")
        )
    }

    func testOtherVideoConnectionErrorsKeepSystemDescription() {
        let error = NWError.posix(.ETIMEDOUT)

        XCTAssertFalse(VideoConnectionErrorPresentation.isConnectionRefused(error))
        XCTAssertTrue(
            VideoConnectionErrorPresentation.message(for: error)
                .contains(error.localizedDescription)
        )
    }

    func testDurationTextFollowsLocale() {
        XCTAssertEqual(
            DurationText.remainingMinutes(123, locale: Locale(identifier: "zh_CN")),
            "2小时3分钟"
        )
        XCTAssertEqual(
            DurationText.remainingMinutes(123, locale: Locale(identifier: "en_US")),
            "2h 3m"
        )
        XCTAssertEqual(DurationText.remainingMinutes(nil), "--")
    }

    func testParsesCommonPrintReportFields() throws {
        let json = """
        {
          "print": {
            "gcode_state": "RUNNING",
            "mc_percent": 42,
            "mc_remaining_time": 93,
            "layer_num": 12,
            "total_layer_num": 180,
            "gcode_file": "benchy.3mf",
            "nozzle_temper": 221.4,
            "nozzle_target_temper": 245,
            "bed_temper": 63,
            "bed_target_temper": 70,
            "chamber_temper": 38,
            "chamber_target_temper": 45
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertEqual(status.activity, .printing)
        XCTAssertEqual(status.progress, 42)
        XCTAssertEqual(status.remainingMinutes, 93)
        XCTAssertEqual(status.currentLayer, 12)
        XCTAssertEqual(status.totalLayers, 180)
        XCTAssertEqual(status.jobName, "benchy.3mf")
        XCTAssertEqual(status.nozzleTemperature, 221.4)
        XCTAssertEqual(status.targetNozzleTemperature, 245)
        XCTAssertEqual(status.bedTemperature, 63)
        XCTAssertEqual(status.targetBedTemperature, 70)
        XCTAssertEqual(status.chamberTemperature, 38)
        XCTAssertEqual(status.targetChamberTemperature, 45)
        XCTAssertNotNil(status.updatedAt)
    }

    func testMissingFieldsRemainEmpty() throws {
        let status = try MQTTReportParser.parse(Data(#"{"print":{"gcode_state":"IDLE"}}"#.utf8))

        XCTAssertEqual(status.activity, .idle)
        XCTAssertNil(status.progress)
        XCTAssertNil(status.remainingMinutes)
        XCTAssertNil(status.nozzleTemperature)
        XCTAssertNil(status.bedTemperature)
    }

    func testStringNumbersAreAccepted() throws {
        let status = try MQTTReportParser.parse(Data(#"{"print":{"mc_percent":"7","nozzle_temper":"215.5","spd_lvl":"4"}}"#.utf8))

        XCTAssertEqual(status.progress, 7)
        XCTAssertEqual(status.nozzleTemperature, 215.5)
        XCTAssertEqual(status.printSpeedMode, .ludicrous)
    }

    func testParsesPrintSpeedModes() throws {
        let modes: [(level: Int, mode: PrintSpeedMode, multiplier: Int, symbolName: String)] = [
            (1, .silent, 50, "moon.zzz.fill"),
            (2, .standard, 100, "gauge.with.dots.needle.50percent"),
            (3, .sport, 124, "bolt.fill"),
            (4, .ludicrous, 166, "rocket.fill")
        ]

        for entry in modes {
            let status = try MQTTReportParser.parse(
                Data(#"{"print":{"spd_lvl":\#(entry.level)}}"#.utf8)
            )
            XCTAssertEqual(status.printSpeedMode, entry.mode)
            XCTAssertEqual(status.printSpeedMode?.multiplier, entry.multiplier)
            XCTAssertEqual(status.printSpeedMode?.symbolName, entry.symbolName)
        }
    }

    func testFallsBackToPrintSpeedMultiplier() throws {
        let status = try MQTTReportParser.parse(Data(#"{"print":{"spd_mag":124}}"#.utf8))

        XCTAssertEqual(status.printSpeedMode, .sport)
    }

    func testIncrementalUpdatePreservesPrintSpeedMode() throws {
        let base = try MQTTReportParser.parse(Data(#"{"print":{"spd_lvl":1}}"#.utf8))
        let update = try MQTTReportParser.parse(Data(#"{"print":{"mc_percent":13}}"#.utf8))

        XCTAssertEqual(base.mergingIncrementalUpdate(update).printSpeedMode, .silent)
    }

    func testModelPreparationUsesDownloadProgress() throws {
        let status = try MQTTReportParser.parse(Data(#"{"print":{"gcode_state":"PREPARE","mc_percent":91,"gcode_file_prepare_percent":"37"}}"#.utf8))

        XCTAssertEqual(status.activity, .preparing)
        XCTAssertEqual(status.primaryTitle, PrinterActivity.preparing.title)
        XCTAssertEqual(status.displayedProgress, 37)
    }

    func testPrintingUsesPrintProgressAfterModelPreparation() throws {
        let status = try MQTTReportParser.parse(Data(#"{"print":{"gcode_state":"RUNNING","mc_percent":42,"gcode_file_prepare_percent":"100"}}"#.utf8))

        XCTAssertEqual(status.activity, .printing)
        XCTAssertEqual(status.displayedProgress, 42)
    }

    func testParsesLegacyCurrentStage() throws {
        let status = try MQTTReportParser.parse(Data(#"{"print":{"stg_cur":"14"}}"#.utf8))

        XCTAssertEqual(status.currentStage, PrinterStage(id: 14))
    }

    func testParsesNestedCurrentStage() throws {
        let status = try MQTTReportParser.parse(Data(#"{"print":{"stage":{"_id":2}}}"#.utf8))

        XCTAssertEqual(status.currentStage, PrinterStage(id: 2))
    }

    func testLegacyCurrentStageTakesPrecedenceWhenBothArePresent() throws {
        let status = try MQTTReportParser.parse(Data(#"{"print":{"stg_cur":14,"stage":{"_id":2}}}"#.utf8))

        XCTAssertEqual(status.currentStage, PrinterStage(id: 14))
    }

    func testIdleCurrentStageClearsIncrementalStage() throws {
        let base = try MQTTReportParser.parse(Data(#"{"print":{"gcode_state":"RUNNING","stg_cur":14}}"#.utf8))
        let update = try MQTTReportParser.parse(Data(#"{"print":{"stg_cur":255}}"#.utf8))

        XCTAssertNil(base.mergingIncrementalUpdate(update).currentStage)
    }

    func testPrimaryTitleUsesStageOnlyWhilePrinting() {
        var status = PrinterStatus()
        status.activity = .printing
        status.currentStage = PrinterStage(id: 14)

        XCTAssertEqual(status.primaryTitle, PrinterStage(id: 14).title)

        status.activity = .paused
        XCTAssertEqual(status.primaryTitle, PrinterActivity.paused.title)
    }

    func testMenuBarTitleShowsStageUntilPrintingBegins() {
        var status = PrinterStatus()
        status.activity = .printing
        status.progress = 42
        status.currentStage = PrinterStage(id: 14)
        XCTAssertEqual(status.menuBarTitle, PrinterStage(id: 14).title)

        status.currentStage = PrinterStage(id: 0)
        XCTAssertEqual(status.menuBarTitle, "42%")

        status.currentStage = nil
        XCTAssertEqual(status.menuBarTitle, "42%")
    }

    func testMenuBarTitleShowsDownloadStateButHidesPausedProgress() {
        var status = PrinterStatus()
        status.activity = .preparing
        status.progress = 91
        status.gcodeFilePreparePercent = 36
        XCTAssertEqual(status.menuBarTitle, PrinterActivity.preparing.title)

        status.activity = .paused
        XCTAssertNil(status.menuBarTitle)
    }

    func testIncrementalUpdatePreservesMissingFields() throws {
        let base = try MQTTReportParser.parse(Data(#"{"print":{"gcode_state":"RUNNING","mc_percent":12,"nozzle_temper":29}}"#.utf8))
        let update = try MQTTReportParser.parse(Data(#"{"print":{"bed_temper":31}}"#.utf8))

        let merged = base.mergingIncrementalUpdate(update)

        XCTAssertEqual(merged.activity, .printing)
        XCTAssertEqual(merged.progress, 12)
        XCTAssertEqual(merged.nozzleTemperature, 29)
        XCTAssertEqual(merged.bedTemperature, 31)
    }

    func testIdleClearsPreviousJobEvenWhenReportRepeatsItsFields() throws {
        let active = try MQTTReportParser.parse(Data(#"{"print":{"gcode_state":"RUNNING","subtask_id":"11","subtask_name":"Old job","gcode_file":"old.gcode","mc_percent":43,"mc_remaining_time":27,"layer_num":42,"nozzle_temper":215,"print_error":117473286}}"#.utf8))
        let idle = try MQTTReportParser.parse(Data(#"{"print":{"gcode_state":"IDLE","subtask_name":"Old job","mc_percent":43}}"#.utf8))
        let idleSnapshot = active.mergingIncrementalUpdate(idle)

        XCTAssertEqual(idleSnapshot.activity, .idle)
        XCTAssertNil(idleSnapshot.subtaskID)
        XCTAssertNil(idleSnapshot.jobName)
        XCTAssertNil(idleSnapshot.gcodeFile)
        XCTAssertNil(idleSnapshot.progress)
        XCTAssertNil(idleSnapshot.remainingMinutes)
        XCTAssertNil(idleSnapshot.currentLayer)
        XCTAssertNil(idleSnapshot.alert)
        XCTAssertEqual(idleSnapshot.nozzleTemperature, 215)
    }

    func testNewSubtaskWithSameFilenameClearsOldMetrics() throws {
        let active = try MQTTReportParser.parse(Data(#"{"print":{"gcode_state":"RUNNING","subtask_id":11,"gcode_file":"part.gcode","mc_percent":43,"mc_remaining_time":27,"layer_num":42,"stg_cur":2}}"#.utf8))
        let next = try MQTTReportParser.parse(Data(#"{"print":{"subtask_id":"12","gcode_file":"part.gcode","mc_percent":1}}"#.utf8))
        let merged = active.mergingIncrementalUpdate(next)

        XCTAssertEqual(merged.activity, .printing)
        XCTAssertEqual(merged.subtaskID, "12")
        XCTAssertEqual(merged.jobName, "part.gcode")
        XCTAssertEqual(merged.progress, 1)
        XCTAssertNil(merged.remainingMinutes)
        XCTAssertNil(merged.currentLayer)
        XCTAssertNil(merged.currentStage)
    }

    func testSameFileStartsFreshAfterTerminalState() throws {
        let finished = try MQTTReportParser.parse(Data(#"{"print":{"gcode_state":"FINISH","subtask_id":"0","subtask_name":"Part","mc_percent":100,"total_layer_num":100}}"#.utf8))
        let next = try MQTTReportParser.parse(Data(#"{"print":{"gcode_state":"PREPARE","subtask_id":"0","subtask_name":"Part","gcode_file_prepare_percent":8}}"#.utf8))
        let merged = finished.mergingIncrementalUpdate(next)

        XCTAssertEqual(merged.jobName, "Part")
        XCTAssertEqual(merged.displayedProgress, 8)
        XCTAssertNil(merged.progress)
        XCTAssertNil(merged.totalLayers)
    }

    func testCompletionEstimateUsesTimeOfRemainingTimeReport() {
        let reportedAt = Date(timeIntervalSince1970: 1_000)
        let first = PrinterStatus(activity: .printing, remainingMinutes: 12, updatedAt: reportedAt)
        let temperature = PrinterStatus(nozzleTemperature: 200, updatedAt: reportedAt.addingTimeInterval(20))
        let firstSnapshot = PrinterStatus.empty.mergingIncrementalUpdate(first)
        let merged = firstSnapshot.mergingIncrementalUpdate(temperature)

        XCTAssertEqual(merged.estimatedCompletionDate, reportedAt.addingTimeInterval(12 * 60))
        XCTAssertNil(merged.mergingIncrementalUpdate(PrinterStatus(activity: .paused)).estimatedCompletionDate)
    }

    func testIncrementalUpdateIgnoresUnknownActivity() throws {
        let base = try MQTTReportParser.parse(Data(#"{"print":{"gcode_state":"RUNNING","mc_percent":12}}"#.utf8))
        let update = try MQTTReportParser.parse(Data(#"{"print":{"gcode_state":"MOVING","mc_percent":13}}"#.utf8))

        let merged = base.mergingIncrementalUpdate(update)

        XCTAssertEqual(merged.activity, .printing)
        XCTAssertEqual(merged.progress, 13)
    }

    func testIncrementalUpdatePreservesAlertWhenAlertFieldsAreMissing() throws {
        let base = try MQTTReportParser.parse(Data(#"{"print":{"hms":[{"attr":402691840,"code":196609}]}}"#.utf8))
        let update = try MQTTReportParser.parse(Data(#"{"print":{"mc_percent":13}}"#.utf8))

        let merged = base.mergingIncrementalUpdate(update)

        XCTAssertEqual(merged.alert, base.alert)
    }

    func testIncrementalUpdateClearsAlertWhenHMSListIsEmpty() throws {
        let base = try MQTTReportParser.parse(Data(#"{"print":{"hms":[{"attr":402691840,"code":196609}]}}"#.utf8))
        let update = try MQTTReportParser.parse(Data(#"{"print":{"hms":[]}}"#.utf8))

        let merged = base.mergingIncrementalUpdate(update)

        XCTAssertNil(merged.alert)
    }

    func testIncrementalUpdateClearsAlertWhenPrintErrorResets() throws {
        let base = try MQTTReportParser.parse(Data(#"{"print":{"print_error":117473286}}"#.utf8))
        let update = try MQTTReportParser.parse(Data(#"{"print":{"print_error":0}}"#.utf8))

        let merged = base.mergingIncrementalUpdate(update)

        XCTAssertNil(merged.alert)
    }

    func testParsesCancelledActivity() throws {
        let status = try MQTTReportParser.parse(Data(#"{"print":{"gcode_state":"CANCELLED"}}"#.utf8))

        XCTAssertEqual(status.activity, .cancelled)
    }

    func testParsesFanStatus() throws {
        let json = """
        {
          "print": {
            "cooling_fan_speed": "15",
            "big_fan1_speed": "6",
            "chamber_fan_speed": "0",
            "heatbreak_fan_speed": "100"
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertEqual(status.fans.partCoolingPercent, 100)
        XCTAssertEqual(status.fans.auxiliaryPercent, 40)
        XCTAssertEqual(status.fans.chamberPercent, 0)
        XCTAssertEqual(status.fans.heatbreakPercent, 100)
        XCTAssertTrue(status.fans.hasAnyValue)
    }

    func testParsesAirductModeFromDeviceAirductData() throws {
        let json = """
        {
          "print": {
            "device": {
              "airduct": {
                "modeCur": 1,
                "modeList": [
                  {"modeId": 0},
                  {"modeId": 1},
                  {"modeId": 2}
                ]
              }
            }
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertEqual(status.airductMode, "heating")
    }

    func testParsesDualNozzleTemperatures() throws {
        let json = """
        {
          "print": {
            "device": {
              "nozzle": {
                "info": [
                  {"id": 0, "diameter": "0.4", "type": "HS01"},
                  {"id": 1, "diameter": "0.2", "type": "HS00"}
                ]
              },
              "extruder": {
                "info": [
                  {"id": 0, "temp": 16056565},
                  {"id": 1, "temp": 5767327}
                ]
              }
            },
            "nozzle_temper": 245
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertEqual(status.rightNozzleTemperature, 245)
        XCTAssertEqual(status.targetRightNozzleTemperature, 245)
        XCTAssertEqual(status.rightNozzleSpecification, NozzleSpecification(diameter: 0.4, type: "hardened_steel"))
        XCTAssertEqual(status.leftNozzleTemperature, 159)
        XCTAssertEqual(status.targetLeftNozzleTemperature, 88)
        XCTAssertEqual(status.leftNozzleSpecification, NozzleSpecification(diameter: 0.2, type: "stainless_steel"))
        XCTAssertEqual(status.nozzleTemperature, 245)
        XCTAssertTrue(status.hasDualNozzleTemperatures)
    }

    func testTreatsSingleModernExtruderAsSingleNozzle() throws {
        let json = """
        {
          "print": {
            "device": {
              "nozzle": {
                "info": [
                  {"id": 0, "diameter": "0.4", "type": "HS01"}
                ]
              },
              "extruder": {
                "info": [
                  {"id": 0, "temp": 16711935}
                ]
              }
            }
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertEqual(status.nozzleTemperature, 255)
        XCTAssertEqual(status.targetNozzleTemperature, 255)
        XCTAssertEqual(status.nozzleSpecification, NozzleSpecification(diameter: 0.4, type: "hardened_steel"))
        XCTAssertFalse(status.hasDualNozzleTemperatures)
    }

    func testParsesSingleNozzleSpecification() throws {
        let status = try MQTTReportParser.parse(Data(#"{"print":{"nozzle_diameter":"0.2","nozzle_type":"stainless_steel","nozzle_temper":220}}"#.utf8))

        XCTAssertEqual(status.nozzleSpecification, NozzleSpecification(diameter: 0.2, type: "stainless_steel"))
        XCTAssertEqual(status.nozzleTemperature, 220)
    }

    func testMatchingDualNozzleSpecificationsAreDisplayedOnce() {
        let specification = NozzleSpecification(diameter: 0.2, type: "stainless_steel")

        XCTAssertEqual(
            NozzleSpecification.combinedTitle(left: specification, right: specification),
            specification.title
        )
    }

    func testParsesCoverImageFileHints() throws {
        let status = try MQTTReportParser.parse(Data(#"{"print":{"file":"/data/Metadata/plate_1.gcode","gcode_file":"widget.gcode.3mf","gcode_file_downloaded":"downloaded.gcode","subtask_name":"Widget","gcode_file_prepare_percent":"100"}}"#.utf8))

        XCTAssertEqual(status.rawFile, "/data/Metadata/plate_1.gcode")
        XCTAssertEqual(status.gcodeFile, "widget.gcode.3mf")
        XCTAssertEqual(status.gcodeFileDownloaded, "downloaded.gcode")
        XCTAssertEqual(status.subtaskName, "Widget")
        XCTAssertEqual(status.gcodeFilePreparePercent, 100)
        XCTAssertEqual(status.jobName, "Widget")
    }

    func testParsesCameraStreamURL() throws {
        let status = try MQTTReportParser.parse(Data(#"{"print":{"ipcam":{"rtsp_url":"rtsp://192.168.1.50/streaming/live/1"}}}"#.utf8))

        XCTAssertEqual(status.cameraStreamURL, "rtsp://192.168.1.50/streaming/live/1")
    }

    func testVideoStreamURLBuilderUsesConfiguredHostWithMQTTPath() {
        var status = BambuCompanion.PrinterStatus.empty
        status.cameraStreamURL = "rtsp://192.0.2.50/streaming/live/2?quality=high"
        let configuration = PrinterConfiguration(
            displayName: "",
            host: "198.51.100.20",
            serialNumber: "SERIAL",
            accessCode: "12345678"
        )

        let url = VideoStreamURLBuilder.url(configuration: configuration, status: status)

        XCTAssertEqual(url?.absoluteString, "rtsps://bblp:12345678@198.51.100.20:322/streaming/live/2?quality=high")
    }

    func testVideoStreamURLBuilderFallsBackToDefaultLANURL() {
        let configuration = PrinterConfiguration(
            displayName: "",
            host: "https://192.168.1.20:443",
            serialNumber: "SERIAL",
            accessCode: "12345678"
        )

        let url = VideoStreamURLBuilder.url(configuration: configuration, status: BambuCompanion.PrinterStatus.empty)

        XCTAssertEqual(url?.absoluteString, "rtsps://bblp:12345678@192.168.1.20:322/streaming/live/1")
    }

    func testParsesAMSUnitsFromReportedTrays() throws {
        let json = """
        {
          "print": {
            "ams": {
              "ams": [
                {
                  "id": "0",
                  "humidity": "2",
                  "humidity_raw": 41,
                  "temp": "34.5",
                  "dry_time": 125,
                  "dry_setting": {
                    "dry_temperature": 55,
                    "dry_filament": "PETG"
                  },
                  "tray": [
                    {
                      "id": "0",
                      "tray_type": "PETG",
                      "tray_color": "FFFFFFFF",
                      "remain": 63,
                      "tray_id_name": "Bambu PETG HF",
                      "tray_sub_brands": "Bambu",
                      "tag_uid": "1234567890ABCDEF",
                      "tray_info_idx": "GFG99",
                      "tray_diameter": "1.75",
                      "tray_weight": "1000",
                      "nozzle_temp_min": "230",
                      "nozzle_temp_max": "260"
                    },
                    {"id": "1", "tray_type": "PLA", "tray_color": "00FF00FF", "remain": -1},
                    {"id": "3", "tray_type": "ASA", "tray_color": "00000000", "remain": 120}
                  ]
                },
                {
                  "id": "1",
                  "tray": [
                    {"id": "0", "tray_type": "ABS", "tray_color": "#FF0000FF"}
                  ]
                }
              ]
            }
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertEqual(status.amsUnits.count, 2)
        XCTAssertEqual(status.amsUnits[0].name, "AMS 1")
        XCTAssertEqual(status.amsUnits[0].temperature, 34.5)
        XCTAssertEqual(status.amsUnits[0].humidityIndex, 2)
        XCTAssertEqual(status.amsUnits[0].humidityPercent, 41)
        XCTAssertEqual(status.amsUnits[0].dryingRemainingMinutes, 125)
        XCTAssertEqual(status.amsUnits[0].dryingTemperature, 55)
        XCTAssertEqual(status.amsUnits[0].dryingFilament, "PETG")
        XCTAssertTrue(status.amsUnits[0].isDrying)
        XCTAssertEqual(status.amsUnits[0].slots.count, 3)
        XCTAssertEqual(status.amsUnits[0].slots.map(\.index), [0, 1, 3])
        XCTAssertEqual(status.amsUnits[0].slots.map(\.material), ["PETG", "PLA", "ASA"])
        XCTAssertEqual(status.amsUnits[0].slots[0].colorHex, "FFFFFF")
        XCTAssertEqual(status.amsUnits[0].slots[0].remainingPercent, 63)
        XCTAssertEqual(status.amsUnits[0].slots[0].name, "Bambu PETG HF")
        XCTAssertEqual(status.amsUnits[0].slots[0].subBrands, "Bambu")
        XCTAssertEqual(status.amsUnits[0].slots[0].tagUID, "1234567890ABCDEF")
        XCTAssertEqual(status.amsUnits[0].slots[0].trayInfoIndex, "GFG99")
        XCTAssertEqual(status.amsUnits[0].slots[0].diameter, 1.75)
        XCTAssertEqual(status.amsUnits[0].slots[0].weight, 1000)
        XCTAssertEqual(status.amsUnits[0].slots[0].remainingWeight, 630)
        XCTAssertEqual(status.amsUnits[0].slots[0].nozzleTemperatureMin, 230)
        XCTAssertEqual(status.amsUnits[0].slots[0].nozzleTemperatureMax, 260)
        XCTAssertEqual(status.amsUnits[0].slots[1].colorHex, "00FF00")
        XCTAssertNil(status.amsUnits[0].slots[1].remainingPercent)
        XCTAssertEqual(status.amsUnits[0].slots[2].colorHex, "000000")
        XCTAssertEqual(status.amsUnits[0].slots[2].remainingPercent, 100)
        XCTAssertEqual(status.amsUnits[1].name, "AMS 2")
        XCTAssertEqual(status.amsUnits[1].slots.map(\.material), ["ABS"])
        XCTAssertEqual(status.amsUnits[1].slots[0].colorHex, "FF0000")
    }

    func testParsesAMSSeriesEvenWhenItMatchesMaterial() throws {
        let json = """
        {
          "print": {
            "ams": {
              "ams": [
                {
                  "id": "0",
                  "tray": [
                    {
                      "id": "3",
                      "tray_type": "ABS",
                      "tray_sub_brands": "ABS",
                      "tray_color": "000000FF"
                    }
                  ]
                }
              ]
            }
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertEqual(status.amsUnits.first?.slots.first?.material, "ABS")
        XCTAssertEqual(status.amsUnits.first?.slots.first?.subBrands, "ABS")
    }

    func testParsesBambuAMSSeries() throws {
        let json = """
        {
          "print": {
            "ams": {
              "ams": [
                {
                  "id": "0",
                  "tray": [
                    {
                      "id": "0",
                      "tray_type": "PETG",
                      "tray_sub_brands": "Bambu Lab",
                      "tray_color": "FFFFFFFF"
                    }
                  ]
                }
              ]
            }
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertEqual(status.amsUnits.first?.slots.first?.subBrands, "Bambu Lab")
    }

    func testParsesAMSHTDisplayName() throws {
        let json = """
        {
          "print": {
            "ams": {
              "ams": [
                {
                  "id": "128",
                  "tray": [
                    {"id": "0", "tray_type": "PETG", "tray_color": "FFFFFFFF"}
                  ]
                }
              ]
            }
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertEqual(status.amsUnits.first?.name, "AMS HT 1")
        XCTAssertEqual(status.amsUnits.first?.slots.count, 1)
        XCTAssertEqual(status.amsUnits.first?.slots.first?.material, "PETG")
    }

    func testParsesEncodedChamberTemperatureAndPrintError() throws {
        let json = """
        {
          "print": {
            "print_error": 117473286,
            "device": {
              "bed": {
                "info": {
                  "temp": 4587580
                }
              },
              "ctc": {
                "info": {
                  "temp": 3276843
                }
              }
            }
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertEqual(status.bedTemperature, 60)
        XCTAssertEqual(status.targetBedTemperature, 70)
        XCTAssertEqual(status.chamberTemperature, 43)
        XCTAssertEqual(status.targetChamberTemperature, 50)
        XCTAssertNotEqual(status.alert?.title, "Print error")
        XCTAssertNil(status.alert?.detail)
    }

    func testParsesCancelledPrintErrorMessageAsAlertTitle() throws {
        let status = try MQTTReportParser.parse(Data(#"{"print":{"print_error":50348044}}"#.utf8))

        XCTAssertNotEqual(status.alert?.title, "Print error")
        XCTAssertNil(status.alert?.detail)
        XCTAssertTrue(
            status.alert?.title.localizedCaseInsensitiveContains("canceled") == true ||
                status.alert?.title.contains("取消") == true
        )
    }

    func testParsesHMSWarningMessageAsAlertTitle() throws {
        let json = """
        {
          "print": {
            "hms": [
              {
                "attr": 402691840,
                "code": 196609
              }
            ]
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertTrue(status.alert?.title.contains("AMS-HT") == true)
        XCTAssertNil(status.alert?.detail)
        XCTAssertEqual(status.alert?.source, .hms)
        XCTAssertEqual(status.alert?.code, "HMS_1800_9700_0003_0001")
        XCTAssertEqual(status.alert?.notificationRepeatPolicy, .everyOccurrence)
        XCTAssertEqual(
            status.alert?.wikiURL?.absoluteString,
            "https://wiki.bambulab.com/en/h2d/troubleshooting/hmscode/0700_9700_0003_0001"
        )
    }

    func testMarksOnlyTransientChamberTemperatureWarningsAsOncePerPrint() throws {
        let advisories = [
            (attr: 0x0300_A700, code: 0x0003_0001, expectedCode: "HMS_0300_A700_0003_0001"),
            (attr: 0x0300_0100, code: 0x0003_000F, expectedCode: "HMS_0300_0100_0003_000F")
        ]

        for advisory in advisories {
            let json = #"{"print":{"hms":[{"attr":\#(advisory.attr),"code":\#(advisory.code)}]}}"#
            let status = try MQTTReportParser.parse(Data(json.utf8))

            XCTAssertEqual(status.alert?.code, advisory.expectedCode)
            XCTAssertEqual(status.alert?.notificationRepeatPolicy, .oncePerPrint)
        }
    }

    func testHidesHMSWarningWithoutMessage() throws {
        let status = try MQTTReportParser.parse(
            Data(#"{"print":{"hms":[{"attr":83887616,"code":131184}]}}"#.utf8)
        )

        XCTAssertNil(status.alert)
    }

    func testSkipsHMSWarningWithoutMessageAndDisplaysNextKnownWarning() throws {
        let json = """
        {
          "print": {
            "hms": [
              {
                "attr": 83887616,
                "code": 131184
              },
              {
                "attr": 402691840,
                "code": 196609
              }
            ]
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertTrue(status.alert?.title.contains("AMS-HT") == true)
        XCTAssertEqual(status.alert?.source, .hms)
    }

    func testHMSErrorCatalogLoadsOfficialEnglishResources() throws {
        let resourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BambuCompanion/HMSResources", isDirectory: true)
        let catalog = HMSErrorCatalog(resourceDirectoryURL: resourceURL)

        XCTAssertEqual(
            catalog.text(forRawCode: "1800_9700_0003_0001", preferredLanguages: ["en"]),
            "AMS-HT A chamber temperature is too high; auxiliary feeding or RFID reading is currently not allowed."
        )
        XCTAssertEqual(
            catalog.text(forRawCode: "0300_400C", preferredLanguages: ["en"]),
            "The task was canceled."
        )
    }

    func testParsesActiveAMSSlotFromTrayNow() throws {
        let json = """
        {
          "print": {
            "ams": {
              "tray_now": "5",
              "ams": [
                {
                  "id": "0",
                  "tray": [
                    {"id": "0", "tray_type": "PLA"},
                    {"id": "1", "tray_type": "PLA"}
                  ]
                },
                {
                  "id": "1",
                  "tray": [
                    {"id": "0", "tray_type": "PETG"},
                    {"id": "1", "tray_type": "ASA"}
                  ]
                }
              ]
            }
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertFalse(status.amsUnits[0].slots[1].isActive)
        XCTAssertTrue(status.amsUnits[1].slots[1].isActive)
    }

    func testParsesActiveAMSSlotFromDualNozzleSnow() throws {
        let json = """
        {
          "print": {
            "device": {
              "extruder": {
                "state": 18,
                "info": [
                  {"id": 0, "snow": 259},
                  {"id": 1, "snow": 3}
                ]
              }
            },
            "ams": {
              "tray_now": 255,
              "ams": [
                {
                  "id": "0",
                  "tray": [
                    {"id": "0", "tray_type": "PETG"},
                    {"id": "1", "tray_type": "PLA"},
                    {"id": "2", "tray_type": "ASA"},
                    {"id": "3", "tray_type": "PETG"}
                  ]
                },
                {
                  "id": "1",
                  "tray": [
                    {"id": "0", "tray_type": "PETG"},
                    {"id": "1", "tray_type": "PLA"},
                    {"id": "2", "tray_type": "ASA"},
                    {"id": "3", "tray_type": "PETG"}
                  ]
                }
              ]
            }
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertTrue(status.amsUnits[0].slots[3].isActive)
        XCTAssertFalse(status.amsUnits[1].slots[3].isActive)
    }

    func testExternalSpoolOverridesStaleActiveAMSSlot() throws {
        let json = """
        {
          "print": {
            "device": {
              "extruder": {
                "state": 0,
                "info": [
                  {"id": 0, "snow": 1}
                ]
              }
            },
            "ams": {
              "tray_now": 254,
              "ams": [
                {
                  "id": "0",
                  "tray": [
                    {"id": "0", "tray_type": "PLA"},
                    {"id": "1", "tray_type": "PETG"}
                  ]
                }
              ]
            }
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertFalse(status.amsUnits[0].slots[0].isActive)
        XCTAssertFalse(status.amsUnits[0].slots[1].isActive)
    }

    func testDualNozzleExternalSpoolDoesNotFallBackToStaleTrayNow() throws {
        let json = """
        {
          "print": {
            "mapping": [65535, 65280],
            "device": {
              "extruder": {
                "state": 2,
                "info": [
                  {"id": 0, "snow": 65280},
                  {"id": 1, "snow": 65279}
                ]
              }
            },
            "ams": {
              "tray_now": 0,
              "ams": [
                {
                  "id": "0",
                  "tray": [
                    {"id": "0", "tray_type": ""},
                    {"id": "1", "tray_type": "PETG"}
                  ]
                }
              ]
            }
          }
        }
        """

        let status = try MQTTReportParser.parse(Data(json.utf8))

        XCTAssertFalse(status.amsUnits[0].slots[0].isActive)
        XCTAssertFalse(status.amsUnits[0].slots[1].isActive)
    }

    func testCoverImageCandidatesPreferSubtaskNameAndSkipMetadataRamdisk() {
        let candidates = CoverImageCandidateBuilder.candidates(
            gcodeFile: "/data/Metadata/plate_1.gcode",
            subtaskName: "Air Slides"
        )

        XCTAssertEqual(candidates, ["Air Slides.3mf", "Air Slides.gcode.3mf"])
    }

    func testCoverImageCandidatesPreferDownloadedFileWhenPresent() {
        let candidates = CoverImageCandidateBuilder.candidates(
            rawFile: "/data/Metadata/plate_2.gcode",
            gcodeFile: "/data/Metadata/plate_1.gcode",
            gcodeFileDownloaded: "Air Slides.gcode.3mf",
            subtaskName: "Air Slides"
        )

        XCTAssertEqual(candidates, ["Air Slides.gcode.3mf", "Air Slides.3mf"])
    }

    func testCoverImageMetadataParserReadsPlateIndex() throws {
        let xml = """
        <config>
          <plate>
            <metadata key="index" value="3"/>
          </plate>
        </config>
        """

        XCTAssertEqual(CoverImageMetadataParser.plateNumber(from: Data(xml.utf8)), 3)
    }

    func testCoverImageMetadataParserReadsPlateIndexFromFileHint() {
        XCTAssertEqual(
            CoverImageMetadataParser.plateNumber(fromFileHint: "/data/Metadata/plate_12.gcode"),
            12
        )
        XCTAssertNil(CoverImageMetadataParser.plateNumber(fromFileHint: "model.gcode.3mf"))
    }

    func testBambuTunnelFrameRoundTripWithPartialBuffer() throws {
        let payload = Data(#"{"result":0}"#.utf8)
        let encoded = BambuTunnelProtocol.encodeFrame(
            magic: BambuTunnelProtocol.controlMagic,
            sequence: 42,
            payload: payload
        )
        var partial = Data(encoded.prefix(12))

        XCTAssertNil(try BambuTunnelProtocol.consumeFrame(from: &partial))

        partial.append(encoded.dropFirst(12))
        XCTAssertEqual(
            try BambuTunnelProtocol.consumeFrame(from: &partial),
            BambuTunnelProtocol.Frame(
                magic: BambuTunnelProtocol.controlMagic,
                sequence: 42,
                payload: payload
            )
        )
        XCTAssertTrue(partial.isEmpty)
    }

    func testBambuTunnelConsumesCoalescedFramesAfterAdvancingDataStartIndex() throws {
        let firstPayload = Data(#"{"result":0}"#.utf8)
        let secondPayload = Data(#"{"result":1}"#.utf8)
        let firstFrame = BambuTunnelProtocol.encodeFrame(
            magic: BambuTunnelProtocol.controlMagic,
            sequence: 41,
            payload: firstPayload
        )
        let secondFrame = BambuTunnelProtocol.encodeFrame(
            magic: BambuTunnelProtocol.controlMagic,
            sequence: 42,
            payload: secondPayload
        )
        var buffer = firstFrame + secondFrame

        XCTAssertEqual(
            try BambuTunnelProtocol.consumeFrame(from: &buffer),
            BambuTunnelProtocol.Frame(
                magic: BambuTunnelProtocol.controlMagic,
                sequence: 41,
                payload: firstPayload
            )
        )
        XCTAssertEqual(
            try BambuTunnelProtocol.consumeFrame(from: &buffer),
            BambuTunnelProtocol.Frame(
                magic: BambuTunnelProtocol.controlMagic,
                sequence: 42,
                payload: secondPayload
            )
        )
        XCTAssertTrue(buffer.isEmpty)
    }

    func testBambuTunnelSplitsJSONAndPNGData() {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x01])
        var payload = Data(#"{"cmdtype":2,"sequence":3,"result":0}"#.utf8)
        payload.append(Data([0x0A, 0x0A]))
        payload.append(png)

        let result = BambuTunnelProtocol.splitJSONAndBinary(payload)

        XCTAssertEqual((result.json?["cmdtype"] as? NSNumber)?.intValue, 2)
        XCTAssertEqual(result.binary, png)
        XCTAssertEqual(BambuTunnelProtocol.imageType(of: result.binary), "png")
    }

    func testBambuTunnelOrdersExactCandidateBeforeNewerFallback() {
        let entries = [
            BambuTunnelModelEntry(name: "Other.gcode.3mf", path: "/cache/Other.gcode.3mf", size: 20, modifiedAt: 200),
            BambuTunnelModelEntry(name: "Air Slides.gcode.3mf", path: "/cache/Air Slides.gcode.3mf", size: 10, modifiedAt: 100)
        ]

        let ordered = BambuTunnelCoverDownloader.orderedEntries(
            entries,
            candidates: ["Air Slides.gcode.3mf"]
        )

        XCTAssertEqual(ordered.map(\.name), ["Air Slides.gcode.3mf", "Other.gcode.3mf"])
    }

    func testBambuTunnelThumbnailSuffixesPreferActivePlate() {
        let job = CoverImageJob(
            host: "printer.local",
            accessCode: "12345678",
            rawFile: "/data/Metadata/plate_3.gcode",
            gcodeFile: nil,
            gcodeFileDownloaded: nil,
            subtaskName: "Model"
        )

        XCTAssertEqual(
            BambuTunnelCoverDownloader.thumbnailSuffixes(for: job),
            [
                "#Metadata/plate_3.png",
                "#Metadata/plate_no_light_3.png",
                "#Metadata/plate_1.png",
                "#Metadata/plate_no_light_1.png",
                "#thumbnail"
            ]
        )
    }

    func testFTPSDirectoryListingParserKeepsFilenamesWithSpaces() {
        let listing = """
        -rw-r--r-- 1 owner group 1234 Jul 03 22:30 0.2mm 层高, 2 层墙, 15% 填充.3mf
        -rw-r--r-- 1 owner group 99 Jul 03 22:31 Air Slides.gcode.3mf
        """

        let entries = FTPSDownloader().parseDirectoryListing(listing, remoteDirectory: "/cache")

        XCTAssertEqual(entries, [
            RemoteDirectoryEntry(path: "/cache/0.2mm 层高, 2 层墙, 15% 填充.3mf", size: 1234),
            RemoteDirectoryEntry(path: "/cache/Air Slides.gcode.3mf", size: 99)
        ])
    }

    func testZIPArchiveReadsDeflatedEntries() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("BambuCompanionZIPArchiveTests-\(UUID().uuidString)", isDirectory: true)
        let metadataDirectory = directory.appendingPathComponent("Metadata", isDirectory: true)
        try FileManager.default.createDirectory(at: metadataDirectory, withIntermediateDirectories: true)
        let entryURL = metadataDirectory.appendingPathComponent("slice_info.config")
        try Data("<config/>".utf8).write(to: entryURL)

        let zipURL = directory.appendingPathComponent("model.3mf")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = directory
        process.arguments = ["-q", zipURL.path, "Metadata/slice_info.config"]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)

        let archive = try ZIPArchive(data: Data(contentsOf: zipURL))

        XCTAssertEqual(try archive.data(named: "Metadata/slice_info.config"), Data("<config/>".utf8))
    }

    func testMQTTPublishPacketExtractsPayload() throws {
        let json = Data(#"{"print":{"gcode_state":"RUNNING"}}"#.utf8)
        var publishPayload = Data()
        publishPayload.appendMQTTString("device/serial/report")
        publishPayload.append(json)

        var buffer = Data([0x30])
        buffer.appendEncodedRemainingLength(publishPayload.count)
        buffer.append(publishPayload)

        let packet = try XCTUnwrap(try buffer.consumeMQTTPacket())

        XCTAssertEqual(packet.type, 0x30)
        XCTAssertEqual(packet.publishMessage?.topic, "device/serial/report")
        XCTAssertEqual(packet.publishMessage?.payload, json)
    }

    func testMQTTPublishPayloadHandlesSlicedData() throws {
        let json = Data(#"{"print":{"mc_percent":12}}"#.utf8)
        var slicedPayload = Data([0xFF])
        slicedPayload.appendMQTTString("device/serial/report")
        slicedPayload.append(json)
        slicedPayload.removeFirst()

        let packet = MQTTPacket(type: 0x30, payload: slicedPayload)

        XCTAssertEqual(packet.publishMessage?.payload, json)
    }

    func testMQTTFramingPreservesIncompleteLengthAndBody() throws {
        let payload = Data(repeating: 65, count: 200)
        var wire = Data([0x30])
        wire.appendEncodedRemainingLength(payload.count)
        wire.append(payload)
        let pingResponse = Data([0xD0, 0x00])

        for split in 0..<wire.count {
            var buffer = Data(wire.prefix(split))
            XCTAssertNil(try buffer.consumeMQTTPacket(), "Split at byte \(split)")
            XCTAssertEqual(buffer, Data(wire.prefix(split)))
            buffer.append(wire.dropFirst(split))
            buffer.append(pingResponse)
            XCTAssertEqual(try buffer.consumeMQTTPacket()?.payload, payload)
            XCTAssertEqual(try buffer.consumeMQTTPacket()?.type, 0xD0)
            XCTAssertTrue(buffer.isEmpty)
        }
    }

    func testMQTTFramingDistinguishesFourByteLengthFromInvalidContinuation() throws {
        var incomplete = Data([0x30, 0x80, 0x80, 0x80, 0x01])
        XCTAssertNil(try incomplete.consumeMQTTPacket())
        XCTAssertEqual(incomplete.count, 5)

        var invalid = Data([0x30, 0x80, 0x80, 0x80, 0x80])
        XCTAssertThrowsError(try invalid.consumeMQTTPacket())
    }

    func testMQTTSubscriptionWaitsForValidReportOnExactTopic() throws {
        let topic = "device/serial/report"
        var subscription = MQTTReportSubscription()
        let connack = MQTTPacket(type: 0x20, payload: Data([0x00, 0x00]))
        let suback = MQTTPacket(type: 0x90, payload: Data([0x00, 0x01, 0x00]))

        XCTAssertEqual(try subscription.receive(connack, reportTopic: topic), [.subscribe])
        XCTAssertEqual(try subscription.receive(suback, reportTopic: topic), [.requestStatus])
        XCTAssertTrue(try subscription.receive(publishPacket("bad JSON", topic: topic), reportTopic: topic).isEmpty)
        XCTAssertTrue(try subscription.receive(publishPacket(#"{"print":{"command":"project_file","result":"success","subtask_id":"123"}}"#, topic: topic), reportTopic: topic).isEmpty)
        XCTAssertTrue(try subscription.receive(publishPacket(#"{"print":{}}"#, topic: topic), reportTopic: topic).isEmpty)
        XCTAssertTrue(try subscription.receive(publishPacket(#"{"print":{"gcode_state":"RUNNING"}}"#, topic: "device/other/report"), reportTopic: topic).isEmpty)

        let actions = try subscription.receive(publishPacket(#"{"print":{"command":"push_status","gcode_state":"IDLE"}}"#, topic: topic), reportTopic: topic)
        guard case .deliverReport(let status) = try XCTUnwrap(actions.first) else {
            return XCTFail("Expected a valid status report")
        }
        XCTAssertEqual(status.activity, .idle)
    }

    func testMQTTSubscriptionBuffersEarlyReportUntilSuccessfulSUBACK() throws {
        let topic = "device/serial/report"
        var subscription = MQTTReportSubscription()
        let connack = MQTTPacket(type: 0x20, payload: Data([0x00, 0x00]))
        _ = try subscription.receive(connack, reportTopic: topic)
        let report = publishPacket(#"{"print":{"mc_percent":12}}"#, topic: topic, type: 0x31)
        XCTAssertTrue(try subscription.receive(report, reportTopic: topic).isEmpty)

        var rejected = subscription
        let rejection = MQTTPacket(type: 0x90, payload: Data([0x00, 0x01, 0x80]))
        XCTAssertThrowsError(try rejected.receive(rejection, reportTopic: topic))
        let suback = MQTTPacket(type: 0x90, payload: Data([0x00, 0x01, 0x00]))
        let actions = try subscription.receive(suback, reportTopic: topic)
        XCTAssertEqual(actions.count, 2)
        XCTAssertEqual(actions.first, .requestStatus)
        guard case .deliverReport(let status) = actions.last else {
            return XCTFail("Expected the buffered report")
        }
        XCTAssertEqual(status.progress, 12)
    }

    private func publishPacket(_ json: String, topic: String, type: UInt8 = 0x30) -> MQTTPacket {
        var payload = Data()
        payload.appendMQTTString(topic)
        payload.append(Data(json.utf8))
        return MQTTPacket(type: type, payload: payload)
    }

    func testPrintNotificationGateOnlyNotifiesOnActivityChangesAfterFirstStatus() {
        var gate = PrintNotificationGate()

        XCTAssertFalse(gate.observe(activity: .printing))
        XCTAssertFalse(gate.observe(activity: .printing))
        XCTAssertTrue(gate.observe(activity: .paused))
        XCTAssertFalse(gate.observe(activity: .paused))
        XCTAssertTrue(gate.observe(activity: .printing))
    }

    func testPrintNotificationGateSupportsCancelledActivity() {
        var gate = PrintNotificationGate()

        XCTAssertFalse(gate.observe(activity: .printing))
        XCTAssertTrue(gate.observe(activity: .cancelled))
        XCTAssertFalse(gate.observe(activity: .cancelled))
    }

    func testPrintNotificationGateIgnoresNonEffectiveStatuses() {
        var gate = PrintNotificationGate()

        XCTAssertFalse(gate.observe(activity: .idle))
        XCTAssertFalse(gate.observe(activity: .unknown))
        XCTAssertFalse(gate.observe(activity: .printing))
        XCTAssertFalse(gate.observe(activity: .idle))
        XCTAssertFalse(gate.observe(activity: .unknown))
        XCTAssertFalse(gate.observe(activity: .printing))
        XCTAssertTrue(gate.observe(activity: .paused))
    }

    func testPrintNotificationGateResetRequiresNewBaseline() {
        var gate = PrintNotificationGate()

        XCTAssertFalse(gate.observe(activity: .printing))
        XCTAssertTrue(gate.observe(activity: .paused))

        gate.reset()

        XCTAssertFalse(gate.observe(activity: .paused))
        XCTAssertFalse(gate.observe(activity: .paused))
    }

    func testPrintNotificationGateDoesNotRepeatSameNotificationAfterNonNotifiableStatus() {
        var gate = PrintNotificationGate()

        XCTAssertFalse(gate.observe(activity: .printing))
        XCTAssertTrue(gate.observe(activity: .finished))
        XCTAssertFalse(gate.observe(activity: .idle))
        XCTAssertFalse(gate.observe(activity: .finished))
        XCTAssertFalse(gate.observe(activity: .unknown))
        XCTAssertFalse(gate.observe(activity: .finished))
        XCTAssertTrue(gate.observe(activity: .paused))
    }

    func testPrintNotificationGateNotifiesWhenHMSAlertAppears() {
        var gate = PrintNotificationGate()
        let alert = PrinterAlert(title: "AMS warning", source: .hms)

        XCTAssertEqual(gate.observe(status: PrinterStatus(activity: .printing)), [])
        XCTAssertEqual(
            gate.observe(status: PrinterStatus(activity: .printing, alert: alert)),
            [.hmsAlert(alert)]
        )
        XCTAssertEqual(gate.observe(status: PrinterStatus(activity: .printing, alert: alert)), [])
    }

    func testHMSWarningWithoutMessageDoesNotTriggerNotification() throws {
        let status = try MQTTReportParser.parse(
            Data(#"{"print":{"hms":[{"attr":83887616,"code":131184}]}}"#.utf8)
        )
        var gate = PrintNotificationGate()

        XCTAssertEqual(gate.observe(status: status), [])
    }

    func testPrintNotificationGateNotifiesWhenHMSAlertChangesOrReappears() {
        var gate = PrintNotificationGate()
        let firstAlert = PrinterAlert(title: "First HMS warning", source: .hms)
        let secondAlert = PrinterAlert(title: "Second HMS warning", source: .hms)

        XCTAssertEqual(gate.observe(status: PrinterStatus(activity: .printing, alert: firstAlert)), [.hmsAlert(firstAlert)])
        XCTAssertEqual(gate.observe(status: PrinterStatus(activity: .printing, alert: secondAlert)), [.hmsAlert(secondAlert)])
        XCTAssertEqual(gate.observe(status: PrinterStatus(activity: .printing)), [])
        XCTAssertEqual(gate.observe(status: PrinterStatus(activity: .printing, alert: secondAlert)), [.hmsAlert(secondAlert)])
    }

    func testPrintNotificationGateOnlyNotifiesTransientAdvisoryOncePerPrint() {
        var gate = PrintNotificationGate()
        let chamberTemperatureAlert = PrinterAlert(
            title: "Chamber temperature is high",
            source: .hms,
            code: "HMS_0300_A700_0003_0001",
            notificationRepeatPolicy: .oncePerPrint
        )
        let slowCoolingAlert = PrinterAlert(
            title: "Heatbed cooling is slow",
            source: .hms,
            code: "HMS_0300_0100_0003_000F",
            notificationRepeatPolicy: .oncePerPrint
        )

        XCTAssertEqual(
            gate.observe(status: PrinterStatus(activity: .printing, alert: chamberTemperatureAlert)),
            [.hmsAlert(chamberTemperatureAlert)]
        )
        XCTAssertEqual(gate.observe(status: PrinterStatus(activity: .printing)), [])
        XCTAssertEqual(gate.observe(status: PrinterStatus(activity: .printing, alert: chamberTemperatureAlert)), [])
        XCTAssertEqual(
            gate.observe(status: PrinterStatus(activity: .printing, alert: slowCoolingAlert)),
            [.hmsAlert(slowCoolingAlert)]
        )
        XCTAssertEqual(gate.observe(status: PrinterStatus(activity: .printing)), [])
        XCTAssertEqual(gate.observe(status: PrinterStatus(activity: .printing, alert: slowCoolingAlert)), [])
    }

    func testPrintNotificationGateAllowsTransientAdvisoryAgainForNextPrint() {
        var gate = PrintNotificationGate()
        let alert = PrinterAlert(
            title: "Chamber temperature is high",
            source: .hms,
            code: "HMS_0300_A700_0003_0001",
            notificationRepeatPolicy: .oncePerPrint
        )

        XCTAssertEqual(
            gate.observe(status: PrinterStatus(activity: .printing, alert: alert)),
            [.hmsAlert(alert)]
        )
        XCTAssertEqual(
            gate.observe(status: PrinterStatus(activity: .finished)),
            [.activity(.finished)]
        )
        XCTAssertEqual(
            gate.observe(status: PrinterStatus(activity: .printing, alert: alert)),
            [.activity(.printing), .hmsAlert(alert)]
        )
    }

    func testPrintNotificationGateIgnoresNonHMSAlerts() {
        var gate = PrintNotificationGate()
        let alert = PrinterAlert(title: "Print error", detail: "0700_8006")

        XCTAssertEqual(gate.observe(status: PrinterStatus(activity: .printing, alert: alert)), [])
    }
}
