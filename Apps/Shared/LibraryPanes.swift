import FluxCore
import SwiftUI

/// شاشة إدخال رمز الرقابة الأبوية.
struct PINPromptView: View {
    let onSuccess: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var wrong = false

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(.cyan)
            Text("enter_pin").font(.title2.weight(.bold))
            SecureField("PIN", text: $pin)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
                #if os(iOS)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                #endif
            if wrong {
                Text("wrong_pin").foregroundStyle(.red)
            }
            HStack(spacing: 16) {
                Button("cancel", role: .cancel) { dismiss() }
                Button("add") {
                    if ParentalLock.verify(pin) {
                        dismiss()
                        onSuccess()
                    } else {
                        wrong = true
                        pin = ""
                    }
                }
                .disabled(pin.count < 4)
            }
        }
        .padding(40)
    }
}

/// شبكة الأفلام من مصادر Xtream.
struct MoviesView: View {
    @ObservedObject var library: LibraryViewModel
    @State private var movies: [MovieItem] = []
    @State private var playing: Channel?
    @State private var loaded = false

    private var columns: [GridItem] {
        #if os(tvOS)
        [GridItem(.adaptive(minimum: 260), spacing: 40)]
        #else
        [GridItem(.adaptive(minimum: 120), spacing: 16)]
        #endif
    }

    var body: some View {
        Group {
            if !loaded {
                ProgressView().controlSize(.large)
            } else if movies.isEmpty {
                ContentUnavailableView("no_movies", systemImage: "film")
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(movies) { movie in
                            Button {
                                playing = movie.asChannel
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    AsyncImage(url: movie.posterURL) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: {
                                        Image(systemName: "film").font(.largeTitle)
                                    }
                                    .aspectRatio(2 / 3, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    Text(movie.name).lineLimit(2).multilineTextAlignment(.leading)
                                    if let category = movie.categoryName {
                                        Text(category).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
            }
        }
        .task {
            movies = await library.loadMovies()
            loaded = true
        }
        .fullScreenCover(item: $playing) { channel in
            PlayerScreen(channel: channel, channels: [channel], library: library)
        }
    }
}

/// قائمة المسلسلات مع صفحة مواسم وحلقات.
struct SeriesView: View {
    @ObservedObject var library: LibraryViewModel
    @State private var series: [SeriesItem] = []
    @State private var loaded = false

    var body: some View {
        Group {
            if !loaded {
                ProgressView().controlSize(.large)
            } else if series.isEmpty {
                ContentUnavailableView("no_series", systemImage: "rectangle.stack")
            } else {
                List(series) { item in
                    NavigationLink {
                        SeriesDetailView(series: item, library: library)
                    } label: {
                        HStack(spacing: 16) {
                            AsyncImage(url: item.posterURL) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                Image(systemName: "rectangle.stack")
                            }
                            .frame(width: 60, height: 90)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name)
                                if let category = item.categoryName {
                                    Text(category).font(.caption).foregroundStyle(.secondary)
                                }
                                if let plot = item.plot {
                                    Text(plot).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                        }
                    }
                }
            }
        }
        .task {
            series = await library.loadSeries()
            loaded = true
        }
    }
}

private struct SeriesDetailView: View {
    let series: SeriesItem
    @ObservedObject var library: LibraryViewModel
    @State private var seasons: [(season: Int, episodes: [EpisodeItem])] = []
    @State private var playing: Channel?

    var body: some View {
        List {
            ForEach(seasons, id: \.season) { season in
                Section {
                    ForEach(season.episodes) { episode in
                        Button {
                            playing = episode.asChannel
                        } label: {
                            HStack {
                                Text("\(episode.episodeNumber)")
                                    .font(.headline.monospacedDigit())
                                    .frame(width: 44)
                                Text(episode.title)
                                Spacer()
                                Image(systemName: "play.circle.fill").foregroundStyle(.cyan)
                            }
                        }
                    }
                } header: {
                    HStack(spacing: 6) {
                        Text("season")
                        Text("\(season.season)")
                    }
                }
            }
        }
        .navigationTitle(series.name)
        .task {
            seasons = await library.loadEpisodes(for: series)
        }
        .fullScreenCover(item: $playing) { channel in
            PlayerScreen(channel: channel, channels: [channel], library: library)
        }
    }
}

/// دليل البرامج: الآن والتالي لكل قناة من أول مصدر له دليل.
struct GuideView: View {
    @ObservedObject var library: LibraryViewModel
    @State private var guide: EPGGuide?
    @State private var loaded = false

    var body: some View {
        Group {
            if loaded && guide == nil {
                ContentUnavailableView("guide_empty", systemImage: "list.bullet.rectangle")
            } else {
                List(library.allChannels) { channel in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(channel.name).font(.headline)
                            if channel.supportsServerCatchup {
                                Label("archive_badge", systemImage: "clock.arrow.circlepath")
                                    .font(.caption2).foregroundStyle(.cyan)
                            }
                        }
                        if let guide, let epgID = channel.epgChannelID {
                            let nowNext = guide.nowNext(channelID: epgID)
                            if let now = nowNext.now {
                                Text(now.title).foregroundStyle(.primary)
                                ProgressView(value: progress(of: now))
                                    .tint(.cyan)
                            }
                            if let next = nowNext.next {
                                Text(next.title).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .task {
            if let source = library.state.sources.first(where: { $0.epgURL != nil }),
               let epgURL = source.epgURL {
                guide = try? await XMLTVParser.fetchAndParse(url: epgURL)
            }
            loaded = true
        }
    }

    private func progress(of program: EPGProgram) -> Double {
        let total = program.stop.timeIntervalSince(program.start)
        guard total > 0 else { return 0 }
        return min(1, max(0, Date().timeIntervalSince(program.start) / total))
    }
}
