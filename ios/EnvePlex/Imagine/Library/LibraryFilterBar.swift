import SwiftUI

struct LibraryFilterBar: View {
    let vm: LibraryViewModel
    let libraryKind: PlexLibraryKind

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            quickFilterChips
            watchedFilterChips
            decadeFilterChips
            if !vm.genres.isEmpty {
                genreChips
            }
        }
    }

    private var quickFilterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(availableQuickFilters, id: \.self) { filter in
                    MarqueeChip(title: quickFilterLabel(filter), isSelected: vm.quickFilter == filter) {
                        Task { await vm.applyQuickFilter(filter) }
                    }
                }
            }
            .padding(.horizontal, 24)
        }
    }

    private var availableQuickFilters: [LibraryQuickFilter] {
        LibraryQuickFilter.allCases.filter {
            $0 != .recentlyAired || vm.supportsRecentlyAired
        }
    }

    private func quickFilterLabel(_ filter: LibraryQuickFilter) -> String {
        if filter == .recentlyAired, libraryKind == .movie {
            return "Recently Released"
        }
        return filter.label
    }

    private var watchedFilterChips: some View {
        HStack(spacing: 8) {
            ForEach(WatchedFilter.allCases, id: \.self) { filter in
                MarqueeChip(title: filter.label, isSelected: vm.watchedFilter == filter) {
                    vm.watchedFilter = filter
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
    }

    private var decadeFilterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DecadeFilter.allCases, id: \.self) { decade in
                    MarqueeChip(title: decade.label, isSelected: vm.decadeFilter == decade) {
                        vm.decadeFilter = decade
                    }
                }
            }
            .padding(.horizontal, 24)
        }
    }

    private var genreChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                MarqueeChip(title: "All", isSelected: vm.selectedGenres.isEmpty) {
                    Task { await vm.clearGenres() }
                }
                ForEach(vm.genres) { genre in
                    MarqueeChip(title: genre.title, isSelected: vm.selectedGenres.contains(genre.key)) {
                        Task { await vm.toggleGenre(genre) }
                    }
                }
            }
            .padding(.horizontal, 24)
        }
    }
}
