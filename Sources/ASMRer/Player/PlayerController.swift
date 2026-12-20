import AVFoundation
import Foundation

/// Authoritative playback state machine, a port of `src/player.ts`.
/// `AVPlayer` is only the executor; queue, repeat, shuffle and statistics live here.
@MainActor
final class PlayerController: ObservableObject {
    @Published private(set) var state = PlayerState()
    @Published private(set) var queue: [QueueItem] = []
    @Published private(set) var queueIndex = -1

    let av = AVPlayer()

    var settingsProvider: () -> AppSettings = { AppSettings() }
    var onRecordHistory: ((QueueItem) -> Void)?
    var onRecordPlay: ((QueueItem) -> Void)?
    var onListening: ((Double, QueueItem) -> Void)?
    var onPersist: ((SavedPlayer) -> Void)?
    var onErrorToast: ((String) -> Void)?
    var onTrackChanged: ((QueueItem?) -> Void)?

    private var shuffleHistory: [Int] = []
    private var lastPositionEvent: Double = 0
    private var lastPublishedSecond: Int = -1
    private var lastPersist: Date = .distantPast
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?

    init() {
        let settings = settingsProvider()
        state.volume = min(100, max(0, settings.defaultVolume))
        state.speed = min(2, max(0.5, settings.defaultSpeed))
        av.volume = Float(state.volume / 100)
        // Allow sending audio to AirPlay receivers (HomePod, Apple TV…).
        av.allowsExternalPlayback = true
        installObservers()
    }

    deinit {
        if let timeObserver { av.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    private func installObservers() {
        timeObserver = av.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                self?.tick(time.seconds)
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onEnded() }
        }
        timeControlObservation = av.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let waiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            Task { @MainActor in
                guard let self else { return }
                if waiting {
                    self.state.loading = true
                } else if self.state.loading, player.timeControlStatus == .playing {
                    self.state.loading = false
                }
            }
        }
    }

    // MARK: - Snapshot / persistence

    private func broadcast() {
        var next = state
        next.index = queueIndex
        next.queueLength = queue.count
        next.current = queue.indices.contains(queueIndex) ? queue[queueIndex] : nil
        state = next
        persist()
    }

    private func persist() {
        onPersist?(SavedPlayer(
            queue: queue, index: queueIndex, position: state.position,
            repeatMode: state.repeatMode, shuffle: state.shuffle,
            volume: state.volume, speed: state.speed
        ))
    }

    func restore(_ saved: SavedPlayer, queue: [QueueItem]) {
        self.queue = queue
        queueIndex = queue.isEmpty ? -1 : min(max(0, saved.index), queue.count - 1)
        state.repeatMode = saved.repeatMode
        state.shuffle = saved.shuffle
        state.volume = min(100, max(0, saved.volume))
        state.speed = min(2, max(0.5, saved.speed))
        state.position = max(0, saved.position)
        state.duration = queue.indices.contains(queueIndex) ? queue[queueIndex].duration : 0
        state.playing = false
        state.loading = false
        av.volume = Float(state.volume / 100)
        broadcast()
    }

    // MARK: - Queue

    func play(items: [QueueItem], startIndex: Int = 0) {
        guard !items.isEmpty else { return }
        queue = items
        queueIndex = min(max(0, startIndex), items.count - 1)
        shuffleHistory.removeAll()
        state.position = 0
        state.duration = items[queueIndex].duration
        loadCurrent(autoplay: true, position: 0)
    }

    func enqueue(_ items: [QueueItem]) {
        guard !items.isEmpty else { return }
        // Never stack the same track twice: the queue used to grow without
        // bound when a work was added repeatedly.
        let existing = Set(queue.map(\.key))
        let fresh = items.filter { !existing.contains($0.key) }
        guard !fresh.isEmpty else { return }
        let wasEmpty = queue.isEmpty
        queue.append(contentsOf: fresh)
        if wasEmpty {
            queueIndex = 0
            state.duration = queue[0].duration
        }
        broadcast()
    }

    // MARK: - Loading

    private func loadCurrent(autoplay: Bool, position: Double = 0) {
        guard queue.indices.contains(queueIndex) else {
            stop()
            return
        }
        let item = queue[queueIndex]
        state.loading = true
        state.playing = false
        lastPositionEvent = 0
        let upper = item.duration > 0 ? item.duration : .greatestFiniteMagnitude
        state.position = min(max(0, position), upper)
        state.duration = item.duration
        state.error = nil

        guard let url = URL(string: item.url), !item.url.isEmpty else {
            fail("无法播放：媒体地址无效。")
            return
        }
        let asset = AVURLAsset(url: url)
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.audioTimePitchAlgorithm = .timeDomain
        av.replaceCurrentItem(with: playerItem)
        av.volume = Float(state.volume / 100)

        statusObservation = playerItem.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                switch item.status {
                case .readyToPlay:
                    if item.duration.seconds.isFinite, item.duration.seconds > 0 {
                        self.state.duration = item.duration.seconds
                    }
                    self.state.loading = false
                case .failed:
                    self.fail(item.error?.localizedDescription ?? "播放失败")
                default:
                    break
                }
            }
        }

        if state.position > 0 {
            av.seek(
                to: CMTime(seconds: state.position, preferredTimescale: 600),
                toleranceBefore: .zero, toleranceAfter: .zero
            )
        }
        if autoplay {
            av.play()
            av.rate = Float(state.speed)
            state.playing = true
            onRecordHistory?(item)
            onRecordPlay?(item)
        }
        broadcast()
        onTrackChanged?(item)
    }

    private func fail(_ message: String) {
        state.loading = false
        state.playing = false
        state.error = message
        onErrorToast?(message)
        broadcast()
    }

    private func stop() {
        av.pause()
        av.replaceCurrentItem(with: nil)
        queueIndex = -1
        state.playing = false
        state.loading = false
        state.position = 0
        state.duration = 0
        broadcast()
    }

    // MARK: - Transport

    func play() {
        guard queue.indices.contains(queueIndex) else { return }
        if av.currentItem == nil || state.error != nil {
            loadCurrent(autoplay: true, position: state.position)
            return
        }
        av.play()
        av.rate = Float(state.speed)
        state.playing = true
        broadcast()
    }

    func pause() {
        av.pause()
        state.playing = false
        broadcast()
    }

    func toggle() {
        state.playing ? pause() : play()
    }

    private func nextIndex() -> Int? {
        guard !queue.isEmpty else { return nil }
        if state.shuffle, queue.count > 1 {
            for _ in 0..<8 where queue.count > 1 {
                let candidate = Int.random(in: 0..<queue.count)
                if candidate != queueIndex { return candidate }
            }
            return (queueIndex + 1) % queue.count
        }
        if queueIndex + 1 < queue.count { return queueIndex + 1 }
        return state.repeatMode == .all ? 0 : nil
    }

    func next() {
        guard let next = nextIndex() else {
            if !queue.isEmpty {
                av.pause()
                state.playing = false
                state.position = 0
                broadcast()
            }
            return
        }
        shuffleHistory.append(queueIndex)
        queueIndex = next
        loadCurrent(autoplay: true, position: 0)
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if state.position > 4 {
            seek(0)
            return
        }
        let previous: Int?
        if state.shuffle, let last = shuffleHistory.last {
            previous = last
            shuffleHistory.removeLast()
        } else if queueIndex > 0 {
            previous = queueIndex - 1
        } else if state.repeatMode == .all {
            previous = queue.count - 1
        } else {
            previous = nil
        }
        guard let previous else {
            seek(0)
            return
        }
        queueIndex = previous
        loadCurrent(autoplay: true, position: 0)
    }

    func jump(to index: Int) {
        guard queue.indices.contains(index), index != queueIndex else { return }
        shuffleHistory.append(queueIndex)
        queueIndex = index
        loadCurrent(autoplay: true, position: 0)
    }

    func seek(_ position: Double) {
        let upper = state.duration > 0 ? state.duration : .greatestFiniteMagnitude
        state.position = min(max(0, position), upper)
        if av.currentItem != nil {
            av.seek(to: CMTime(seconds: state.position, preferredTimescale: 600))
        }
        broadcast()
    }

    func seekBy(_ delta: Double) {
        seek(state.position + delta)
    }

    func setVolume(_ volume: Double) {
        state.volume = min(100, max(0, volume.rounded()))
        av.volume = Float(state.volume / 100)
        broadcast()
    }

    func setSpeed(_ speed: Double) {
        state.speed = min(2, max(0.5, (speed * 100).rounded() / 100))
        if state.playing { av.rate = Float(state.speed) }
        broadcast()
    }

    func setRepeat(_ mode: RepeatMode) {
        state.repeatMode = mode
        broadcast()
    }

    func cycleRepeat() {
        switch state.repeatMode {
        case .off: setRepeat(.all)
        case .all: setRepeat(.one)
        case .one: setRepeat(.off)
        }
    }

    func setShuffle(_ enabled: Bool) {
        state.shuffle = enabled
        shuffleHistory.removeAll()
        broadcast()
    }

    func toggleShuffle() {
        setShuffle(!state.shuffle)
    }

    func removeFromQueue(_ index: Int) {
        guard queue.indices.contains(index) else { return }
        queue.remove(at: index)
        if queue.isEmpty {
            clearQueue()
            return
        }
        if index < queueIndex {
            queueIndex -= 1
            broadcast()
        } else if index == queueIndex {
            queueIndex = min(queueIndex, queue.count - 1)
            state.position = 0
            state.duration = queue[queueIndex].duration
            loadCurrent(autoplay: state.playing, position: 0)
        } else {
            broadcast()
        }
    }

    func clearQueue() {
        av.pause()
        av.replaceCurrentItem(with: nil)
        queue.removeAll()
        queueIndex = -1
        shuffleHistory.removeAll()
        state.playing = false
        state.loading = false
        state.position = 0
        state.duration = 0
        broadcast()
    }

    // MARK: - Events

    private func tick(_ seconds: Double) {
        guard seconds.isFinite else { return }
        let next = max(0, seconds)
        if state.playing, let current = state.current,
           next > lastPositionEvent, next - lastPositionEvent <= 5 {
            onListening?(next - lastPositionEvent, current)
        }
        lastPositionEvent = next

        // The time observer fires four times per second. Publishing every
        // sample re-renders the whole UI at 4 Hz, so only publish when the
        // displayed second actually changes.
        let wholeSecond = Int(next)
        if wholeSecond != lastPublishedSecond {
            lastPublishedSecond = wholeSecond
            state.position = next
        }
        if let duration = av.currentItem?.duration.seconds,
           duration.isFinite, duration > 0,
           abs(duration - state.duration) > 0.05 {
            state.duration = duration
        }
        if Date().timeIntervalSince(lastPersist) > 5 {
            lastPersist = Date()
            persist()
        }
    }

    private func onEnded() {
        guard state.current != nil else { return }
        if state.repeatMode == .one {
            state.position = 0
            loadCurrent(autoplay: true, position: 0)
            return
        }
        let settings = settingsProvider()
        if settings.autoNext || state.repeatMode == .all {
            let before = queueIndex
            next()
            if queueIndex == before {
                av.pause()
                state.playing = false
                state.position = 0
                broadcast()
            }
        } else {
            av.pause()
            state.playing = false
            state.position = 0
            broadcast()
        }
    }
}
