import Foundation
import WebKit

/// Gives the page of a player its text and the parts of a file that it asks for. WebKit cannot open the files of the app itself, and this way they can be on
/// any drive.
final class WebVideoFile: NSObject, WKURLSchemeHandler {
    static let scheme = "psmt-video"
    static let address = URL(string: "psmt-video://player/")!
    /// The name that the page has for the file.
    private static let media = "/media"
    private static let type = "video/webm"
    private static let block = 1 << 19
    /// WebKit keeps everything that it gets in memory, so the page has to ask for more than this.
    private static let first = 16 << 20
    private static let step = 8 << 20

    /// The file of the page. It is opened with the first question for it.
    private final class Opened: @unchecked Sendable {
        private let open: () throws -> RandomSource
        private let source = Atomic<RandomSource?>(nil)

        init(_ open: @escaping () throws -> RandomSource) { self.open = open }

        deinit { source.value?.close() }

        func get() throws -> RandomSource {
            try source.run {
                if let file = $0 { return file }
                let file = try open()
                $0 = file
                return file
            }
        }
    }

    /// An answer that is on its way.
    private final class Answer {
        let task: WKURLSchemeTask
        let file: Opened
        /// Position of the next byte.
        var position = 0
        var end = 0
        /// True for an answer that goes up to the end of the file. The page decides how fast it gets it.
        let isOpen: Bool
        var isWaiting = false

        init(_ task: WKURLSchemeTask, _ file: Opened, isOpen: Bool) {
            self.task = task
            self.file = file
            self.isOpen = isOpen
        }
    }

    /// Runs on the main thread when the file cannot be read.
    private let onError: (Error) -> Void
    private let worker = DispatchQueue(label: "web video", qos: .userInitiated, attributes: .concurrent)
    /// WebKit calls on the main thread, and its answers have to come from there. Only the reading happens on other threads.
    private var file: Opened?
    private var answers: [ObjectIdentifier: Answer] = [:]
    private var allowed = 0

    init(onError: @escaping (Error) -> Void = { _ in }) { self.onError = onError }

    /// True while the page waits for data that is being read.
    var isBusy: Bool { answers.values.contains { !$0.isWaiting } }

    /// Changes the file, or takes it away with nil.
    func use(_ open: (() throws -> RandomSource)?) {
        file = open.map(Opened.init)
        cancel()
    }

    /// Ends all answers. The next page can ask for the file from the start again.
    func cancel() {
        allowed = Self.first
        // WebKit has no use for the old ones any more, but it can take a moment until it says so.
        for answer in answers.values { answer.task.didFailWithError(URLError(.cancelled)) }
        answers = [:]
    }

    /// The page needs more of a file that it loads as a whole.
    func sendMore() {
        for answer in answers.values where answer.isWaiting {
            allowed = max(allowed, answer.position + Self.step)
            answer.isWaiting = false
            send(answer)
        }
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        if url.path != Self.media { return sendPage(task, url) }
        guard let file else { return task.didFailWithError(URLError(.fileDoesNotExist)) }
        let range = Self.rangeOf(task.request.value(forHTTPHeaderField: "Range"))
        let answer = Answer(task, file, isOpen: range?.last == nil)
        answers[ObjectIdentifier(task)] = answer
        work(answer) { file in
            let size = file.size
            let start = min(range?.first ?? 0, size), end = min((range?.last ?? size) + 1, size)
            var fields = ["Content-Type": Self.type, "Content-Length": String(end - start), "Accept-Ranges": "bytes", "Cache-Control": "no-store"]
            if range != nil { fields["Content-Range"] = "bytes \(start)-\(end - 1)/\(size)" }
            let head = HTTPURLResponse(url: url, statusCode: range == nil ? 200 : 206, httpVersion: "HTTP/1.1", headerFields: fields)!
            return { [self] in
                answer.position = start
                answer.end = end
                task.didReceive(head)
                send(answer)
            }
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) { answers[ObjectIdentifier(task)] = nil }

    private func sendPage(_ task: WKURLSchemeTask, _ url: URL) {
        let data = Data(WebVideoPage.text.utf8)
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/html; charset=utf-8", "Content-Length": String(data.count)])!)
        task.didReceive(data)
        task.didFinish()
    }

    /// Sends one block after the other.
    private func send(_ answer: Answer) {
        if answer.position >= answer.end {
            answers[ObjectIdentifier(answer.task)] = nil
            answer.task.didFinish()
            return
        }
        if answer.isOpen && answer.position >= allowed {
            answer.isWaiting = true
            return
        }
        let position = answer.position, count = min(Self.block, answer.end - position)
        work(answer) { file in
            var data = Data(count: count)
            try data.withUnsafeMutableBytes { try file.readFully(position, $0.baseAddress!, count) }
            return { [self] in
                answer.position += count
                answer.task.didReceive(data)
                send(answer)
            }
        }
    }

    /// Reads on another thread and goes on here, unless WebKit has given up the answer meanwhile.
    private func work(_ answer: Answer, _ read: @escaping (RandomSource) throws -> () -> Void) {
        worker.async { [weak self] in
            autoreleasepool {
                let result = Result { try read(answer.file.get()) }
                DispatchQueue.main.async {
                    guard let self, self.answers[ObjectIdentifier(answer.task)] === answer else { return }
                    switch result {
                    case let .success(next): next()
                    case let .failure(error):
                        self.answers[ObjectIdentifier(answer.task)] = nil
                        answer.task.didFailWithError(error)
                        self.onError(error)
                    }
                }
            }
        }
    }

    /// First and last byte of a part. The last one is nil for everything up to the end.
    private static func rangeOf(_ text: String?) -> (first: Int, last: Int?)? {
        guard let text, text.hasPrefix("bytes=") else { return nil }
        let numbers = text.dropFirst("bytes=".count).components(separatedBy: "-")
        guard let first = Int(numbers[0]) else { return nil }
        return (first, numbers.count > 1 ? Int(numbers[1]) : nil)
    }
}

/// A page with nothing but a video. The app shows its own controls and talks to the object `player` of the page.
enum WebVideoPage {
    /// Name of the messages from the page.
    static let messages = "video"

    static let text = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
        <style>
        html, body { margin: 0; width: 100%; height: 100%; overflow: hidden; background: #000; -webkit-user-select: none; -webkit-touch-callout: none; }
        video { display: block; width: 100%; height: 100%; object-fit: fill; pointer-events: none; }
        </style>
        </head>
        <body>
        <video playsinline disablepictureinpicture disableremoteplayback preload="auto"></video>
        <script>
        'use strict';
        const video = document.querySelector('video');
        const tell = (name, value = null) => webkit.messageHandlers.video.postMessage({name, value});
        const fail = reason => tell('error', String(reason));

        // The end of the loaded part around a time, or null when the time is not loaded.
        const loadedUntil = time => {
            for (let i = 0; i < video.buffered.length; i++) if (video.buffered.start(i) <= time + 0.25 && video.buffered.end(i) > time) return video.buffered.end(i);
            return null;
        };

        // Gives the video the parts around the place that is on the screen, and takes the others away again.
        class Feed {
            constructor(list, Source) {
                this.list = list;
                // The parts from first up to last are in the memory, one after the other.
                this.first = 0;
                this.last = -1;
                this.lost = -1;
                this.isBusy = false;
                this.source = new Source();
                this.source.addEventListener('sourceopen', () => this.start().catch(fail), {once: true});
                video.disableRemotePlayback = true;
                video.src = URL.createObjectURL(this.source);
            }

            async start() {
                this.source.duration = this.list.duration;
                this.buffer = this.source.addSourceBuffer(this.list.type);
                const start = await this.load(0, this.list.parts[0][1]);
                // iOS 27 ends the process of the page when the first data arrives before the part of WebKit that draws the pictures is ready.
                await new Promise(done => setTimeout(done, 100));
                await this.append(start);
                for (const name of ['timeupdate', 'seeking', 'waiting']) video.addEventListener(name, () => this.fill());
                await this.fill();
            }

            async load(from, to) {
                const answer = await fetch('media', {headers: {Range: `bytes=${from}-${to - 1}`}});
                return answer.arrayBuffer();
            }

            change(action) {
                return new Promise((done, failed) => {
                    this.buffer.addEventListener('updateend', done, {once: true});
                    try { action(); } catch (error) { failed(error); }
                });
            }

            append(data) { return this.change(() => this.buffer.appendBuffer(data)); }

            remove(from, to) { return this.change(() => this.buffer.remove(from, to)); }

            position(part) { return part < this.list.parts.length ? this.list.parts[part][1] : this.list.end; }

            partAt(time) {
                let low = 0, high = this.list.parts.length - 1;
                while (low < high) {
                    const middle = (low + high + 1) >> 1;
                    if (this.list.parts[middle][0] <= time) low = middle; else high = middle - 1;
                }
                return low;
            }

            async fill() {
                if (this.isBusy || video.error) return;
                this.isBusy = true;
                try { while (await this.step()) {} } catch (error) { fail(error); } finally { this.isBusy = false; }
            }

            // Loads the next part. False when there is enough.
            async step() {
                const time = video.currentTime, at = this.partAt(time), end = loadedUntil(time);
                const isGone = end === null && at <= this.last && this.lost !== at;
                if (at < this.first || at > this.last + 1 || isGone) {
                    // After a jump, or when iOS needed the memory for something else.
                    this.lost = isGone ? at : -1;
                    if (this.last >= this.first) await this.remove(0, Infinity);
                    this.first = at;
                    this.last = at - 1;
                }
                const ahead = end === null ? 0 : end - time;
                const size = this.position(this.last + 1) - this.position(at);
                if (ahead > 20 || (ahead > 4 && size > 48 << 20)) return false;
                const next = this.last + 1;
                if (next >= this.list.parts.length) {
                    if (this.source.readyState === 'open') this.source.endOfStream();
                    return false;
                }
                const old = Math.min(this.partAt(Math.max(0, time - 6)), this.last);
                if (old > this.first) {
                    await this.remove(0, this.list.parts[old][0]);
                    this.first = old;
                }
                const data = await this.load(this.position(next), this.position(next + 1));
                // The user can have jumped to another place meanwhile.
                const now = this.partAt(video.currentTime);
                if (now < this.first || now > next) return true;
                try {
                    await this.append(data);
                } catch (error) {
                    if (error.name !== 'QuotaExceededError') throw error;
                    // The memory is full until more of the video was on the screen.
                    return false;
                }
                this.last = next;
                return true;
            }
        }

        const player = {
            wanted: false,
            // True until the first picture is there.
            isOpening: true,
            // True as soon as the video is at the place where it starts.
            isReady: false,
            files: 0,

            // file: start and plays, repeats, and parts for a large file.
            async open(file) {
                this.file = file;
                this.wanted = file.plays;
                video.loop = file.repeats;
                const Source = self.ManagedMediaSource || self.MediaSource;
                if (file.parts && Source && Source.isTypeSupported(file.parts.type)) new Feed(file.parts, Source); else video.src = 'media';
                // iOS shows no picture of a video that has never played, so a video that has to wait plays a moment without sound.
                video.muted = !this.wanted;
                try {
                    await video.play();
                } catch (error) {
                    if (video.error) return;
                    // The user can stop the video before it has begun.
                    if (error.name !== 'AbortError') return fail(error);
                }
                if (!this.wanted) {
                    video.pause();
                    const sought = new Promise(done => video.addEventListener('seeked', done, {once: true}));
                    video.currentTime = file.start / 1000;
                    await sought;
                }
                video.muted = false;
                this.isOpening = false;
                tellPicture();
                // WebKit plays the sound of a video whose pictures it cannot read. The size of a good one can arrive a moment after the start.
                setTimeout(() => { if (video.videoWidth === 0 && !video.error) tell('blind'); }, 1500);
            },

            play() {
                this.wanted = true;
                video.muted = false;
                video.play().catch(error => { if (error.name !== 'AbortError') fail(error); });
            },

            pause() {
                this.wanted = false;
                video.pause();
            },

            seek(time) {
                this.file.start = time;
                video.currentTime = time / 1000;
            },

            repeat(isOn) { video.loop = isOn; },

            // Draws the picture at a quarter of a video, but not later than after three seconds. The first ones are often black.
            async still(side) {
                try {
                    video.muted = true;
                    video.src = 'media?' + ++this.files;
                    await video.play();
                    video.pause();
                    const sought = new Promise(done => video.addEventListener('seeked', done, {once: true}));
                    const drawn = new Promise(done => { video.requestVideoFrameCallback(done); setTimeout(done, 1500); });
                    video.currentTime = Math.min(video.duration / 4, 3);
                    await sought;
                    await drawn;
                    const width = video.videoWidth, height = video.videoHeight, scale = Math.min(1, side / Math.max(width, height));
                    const canvas = document.createElement('canvas');
                    canvas.width = Math.max(1, Math.round(width * scale));
                    canvas.height = Math.max(1, Math.round(height * scale));
                    canvas.getContext('2d').drawImage(video, 0, 0, canvas.width, canvas.height);
                    return {width, height, picture: canvas.toDataURL('image/jpeg', 0.85).split(',')[1]};
                } finally {
                    // Gives the memory back.
                    video.removeAttribute('src');
                    video.load();
                }
            }
        };

        const tellSize = () => { if (video.videoWidth > 0) tell('size', {width: video.videoWidth, height: video.videoHeight}); };
        const tellPicture = () => { if ((!player.isOpening || player.wanted) && video.readyState >= 2 && video.videoWidth > 0) tell('picture'); };
        const tellTime = () => { if (player.isReady && (!player.isOpening || player.wanted)) tell('time', video.currentTime * 1000); };

        video.addEventListener('loadedmetadata', () => {
            if (!player.file) return;
            tell('ready', isFinite(video.duration) ? video.duration * 1000 : 0);
            tellSize();
            if (player.file.start > 0) video.currentTime = player.file.start / 1000;
            player.isReady = true;
        });
        video.addEventListener('resize', tellSize);
        for (const name of ['loadeddata', 'playing', 'seeked']) video.addEventListener(name, tellPicture);
        video.addEventListener('seeked', tellTime);
        video.addEventListener('ended', () => { player.wanted = false; tell('end'); });
        video.addEventListener('error', () => { if (video.error) fail(`${video.error.code} ${video.error.message}`); });
        // A call or another app can stop the video, and iOS lets it go on afterwards.
        video.addEventListener('pause', () => { if (player.wanted && !video.ended && !video.error) { player.wanted = false; tell('stopped'); } });
        video.addEventListener('playing', () => { if (!player.wanted && !player.isOpening) { player.wanted = true; tell('continued'); } });
        setInterval(() => { if (!video.paused) tellTime(); }, 40);
        // A file without a list of its parts comes as a whole. WebKit would load all of it at once, so the app only sends what is needed soon.
        setInterval(() => {
            const until = loadedUntil(video.currentTime);
            if (video.seeking || video.readyState < 3 || until === null || until - video.currentTime < 20) tell('more');
        }, 150);
        // A process that is asked for its formats too early gives a wrong answer for the rest of its life. After the first pictures of the page it is ready.
        const isDrawn = new Promise(done => { requestAnimationFrame(() => requestAnimationFrame(done)); setTimeout(done, 500); });
        isDrawn.then(() => setTimeout(() => {
            const Source = self.ManagedMediaSource || self.MediaSource;
            tell('loaded', Boolean(Source && Source.isTypeSupported('video/webm; codecs="vp9"')));
        }, 50));
        </script>
        </body>
        </html>
        """
}
