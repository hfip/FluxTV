import XCTest
@testable import FluxCore

final class FluxCoreTests: XCTestCase {
    func testChannelCatchupFlag() {
        let url = URL(string: "https://example.com/live.m3u8")!
        let withArchive = Channel(id: "1", name: "A", streamURL: url, catchupDays: 7)
        let withoutArchive = Channel(id: "2", name: "B", streamURL: url)
        XCTAssertTrue(withArchive.supportsServerCatchup)
        XCTAssertFalse(withoutArchive.supportsServerCatchup)
    }

    func testM3UParsing() {
        let text = """
        #EXTM3U x-tvg-url="http://example.com/epg.xml.gz"
        #EXTINF:-1 tvg-id="ch1" tvg-name="Channel One" tvg-logo="http://example.com/logo.png" group-title="أخبار" catchup="default" catchup-days="7" catchup-source="http://example.com/archive/{utc}.ts",قناة الأخبار
        http://example.com/live/ch1.m3u8
        #EXTINF:-1 group-title="رياضة",قناة الرياضة
        http://example.com/live/sport.ts
        """
        let result = M3UParser.parse(text)
        XCTAssertEqual(result.epgURL?.absoluteString, "http://example.com/epg.xml.gz")
        XCTAssertEqual(result.channels.count, 2)
        XCTAssertEqual(result.channels[0].name, "قناة الأخبار")
        XCTAssertEqual(result.channels[0].groupTitle, "أخبار")
        XCTAssertEqual(result.channels[0].epgChannelID, "ch1")
        XCTAssertEqual(result.channels[0].catchupDays, 7)
        XCTAssertNotNil(result.channels[0].catchupSourceTemplate)
        XCTAssertTrue(result.channels[0].supportsServerCatchup)
        XCTAssertFalse(result.channels[1].supportsServerCatchup)
        XCTAssertEqual(result.channels.searching("رياضة").count, 1)
        XCTAssertEqual(result.channels.groupedByCategory().count, 2)
    }

    func testXMLTVParsingAndGzip() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
          <channel id="ch1"><display-name>Channel One</display-name></channel>
          <programme start="20261213050000 +0300" stop="20261213060000 +0300" channel="ch1">
            <title>Morning Show</title><desc>Daily news</desc>
          </programme>
        </tv>
        """
        let guide = XMLTVParser.parse(data: Data(xml.utf8))
        XCTAssertEqual(guide.channels.first?.displayName, "Channel One")
        XCTAssertEqual(guide.programsByChannel["ch1"]?.first?.title, "Morning Show")

        let gzipped = Data(base64Encoded: "H4sIAAAAAAACA1WPwQrCMAyGX6X0KrPthsND2h0Eb+JBfYCyFVdo09GWqW9vwSkzp5CPJN8P3dM7MpuYbEBJxZZTYrAPg8W7pLfrsdrTTkGeFfSjRjSO2EHSfhRUwWDT5PSrQu2NOiz4jAbYHwG2rCqYYrhH7b0hKeuYJa153YpaNHzHS5ENb3gxSDlMK9au2XLr65BtdkadQsRiTC5jeAD7zID9vpW+JHgD5gOClewAAAA=")!
        XCTAssertTrue(Gzip.isGzip(gzipped))
        let gzGuide = XMLTVParser.parse(data: gzipped)
        XCTAssertEqual(gzGuide.programsByChannel["ch1"]?.first?.title, "Morning Show")
    }

    func testXtreamDecodingAndURLs() throws {
        let json = """
        [{"stream_id":"42","name":"News HD","stream_icon":"http://example.com/n.png",
          "epg_channel_id":"news","category_id":"3","tv_archive":1,"tv_archive_duration":"7"}]
        """
        let streams = try JSONDecoder().decode([XtreamLiveStream].self, from: Data(json.utf8))
        XCTAssertEqual(streams.first?.streamID, 42)
        XCTAssertTrue(streams.first?.supportsArchive == true)

        let client = XtreamClient(credentials: XtreamCredentials(
            serverURL: URL(string: "http://server.example.com:8080")!,
            username: "user", password: "pass"))
        XCTAssertEqual(
            client.liveStreamURL(streamID: 42).absoluteString,
            "http://server.example.com:8080/live/user/pass/42.m3u8")
        let channel = client.channel(from: streams[0], categoryName: "أخبار")
        XCTAssertEqual(channel.catchupDays, 7)
        XCTAssertEqual(channel.xtreamStreamID, 42)
    }

    func testLibraryStoreRoundTrip() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("fluxtv-test-\(UUID().uuidString).json")
        let store = LibraryStore(fileURL: url)
        var state = LibraryState()
        let source = PlaylistSource(name: "قائمتي", kind: .m3u, url: URL(string: "http://example.com/a.m3u"))
        state.sources = [source]
        state.favoriteChannelIDs = ["x/1"]
        store.save(state)
        let loaded = store.load()
        XCTAssertEqual(loaded.sources.first?.name, "قائمتي")
        XCTAssertEqual(loaded.favoriteChannelIDs, ["x/1"])
        try? FileManager.default.removeItem(at: url)
    }

    func testUploaderFormParsing() {
        let fields = LocalWebUploader.formFields(from: Data("name=%D9%82%D8%A7%D8%A6%D9%85%D8%AA%D9%8A&url=http%3A%2F%2Fexample.com%2Fa.m3u".utf8))
        XCTAssertEqual(fields["url"], "http://example.com/a.m3u")
        XCTAssertEqual(fields["name"], "قائمتي")
    }

    func testCatchupResolverTemplate() {
        let channel = Channel(
            id: "1", name: "A",
            streamURL: URL(string: "http://example.com/live.m3u8")!,
            catchupDays: 7,
            catchupSourceTemplate: "http://example.com/archive/{utc}/{duration}.ts")
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let url = CatchupResolver.archiveURL(channel: channel, start: start, durationMinutes: 60)
        XCTAssertEqual(url?.absoluteString, "http://example.com/archive/1700000000/3600.ts")
        XCTAssertTrue(CatchupResolver.isWithinArchive(
            channel: channel, programStart: Date().addingTimeInterval(-3600)))
        XCTAssertFalse(CatchupResolver.isWithinArchive(
            channel: channel, programStart: Date().addingTimeInterval(-8 * 86_400)))
    }

    func testTimeshiftHLSParsingAndPlaylist() {
        let playlist = """
        #EXTM3U
        #EXT-X-TARGETDURATION:6
        #EXT-X-MEDIA-SEQUENCE:100
        #EXTINF:6.0,
        seg100.ts
        #EXTINF:5.5,
        https://cdn.example.com/seg101.ts
        """
        let entries = TimeshiftProxy.parseSegments(
            playlist: playlist, baseURL: URL(string: "http://example.com/live/index.m3u8")!)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].key, "seq-100")
        XCTAssertEqual(entries[0].url.absoluteString, "http://example.com/live/seg100.ts")
        XCTAssertEqual(entries[1].duration, 5.5)

        let master = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=800000
        low/index.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=4000000
        high/index.m3u8
        """
        XCTAssertEqual(
            TimeshiftProxy.variantURL(in: master, baseURL: URL(string: "http://example.com/master.m3u8")!)?.absoluteString,
            "http://example.com/high/index.m3u8")

        let segments = [
            TimeshiftSegment(index: 5, duration: 6, fileName: "seg5.ts", downloadedAt: Date(), byteCount: 10),
            TimeshiftSegment(index: 6, duration: 6, fileName: "seg6.ts", downloadedAt: Date(), byteCount: 10)
        ]
        let text = TimeshiftProxy.playlistText(segments: segments)
        XCTAssertTrue(text.contains("#EXT-X-MEDIA-SEQUENCE:5"))
        XCTAssertTrue(text.contains("segments/seg6.ts"))
        XCTAssertFalse(text.contains("#EXT-X-ENDLIST"))
    }

    func testSeriesInfoDecoding() throws {
        let json = """
        {"episodes":{"1":[{"id":"101","title":"Pilot","container_extension":"mkv","season":1,"episode_num":1},
                          {"id":"102","title":"Second","container_extension":"mkv","season":1,"episode_num":2}],
                     "2":[{"id":"201","title":"Return","container_extension":"mp4","season":2,"episode_num":1}]}}
        """
        let info = try JSONDecoder().decode(XtreamSeriesInfo.self, from: Data(json.utf8))
        XCTAssertEqual(info.seasons.count, 2)
        XCTAssertEqual(info.seasons[0].episodes.count, 2)
        XCTAssertEqual(info.seasons[1].episodes.first?.title, "Return")
    }
}
