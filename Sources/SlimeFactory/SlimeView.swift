import AppKit
import MetalKit
import SwiftUI

var sharedSaveCanvas: (() -> Void)?

final class FrameClock: ObservableObject {
    @Published var frame: Int = 0
}

let sharedFrameClock = FrameClock()

struct FrameSyncedOverlay: View {
    let world: World
    @ObservedObject var clock: FrameClock

    var body: some View {
        OverlayView(world: world, tick: Double(clock.frame))
            .id(clock.frame)
    }
}

final class SlimeMTKView: MTKView, MTKViewDelegate {
    let world: World
    let renderer: Renderer
    private var lastTime = CACurrentMediaTime()
    private var tracking: NSTrackingArea?
    private var menuBody: SoftBody?
    private var menuRope: Rope?

    init(world: World) {
        self.world = world
        let device = MTLCreateSystemDefaultDevice()!
        self.renderer = Renderer(device: device, format: .bgra8Unorm)
        super.init(frame: .zero, device: device)
        colorPixelFormat = .bgra8Unorm
        preferredFramesPerSecond = 60
        delegate = self
    }

    required init(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        guard let window else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(occlusionChanged),
                                               name: NSWindow.didChangeOcclusionStateNotification, object: window)
        occlusionChanged()
    }

    @objc private func occlusionChanged() {
        let visible = window?.occlusionState.contains(.visible) ?? false
        preferredFramesPerSecond = visible ? 60 : 20
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }

    private func point(_ e: NSEvent) -> V2 {
        let p = convert(e.locationInWindow, from: nil)
        return V2(Float(p.x), Float(p.y))
    }

    override func mouseMoved(with event: NSEvent) { world.mouseMoved(point(event)) }
    override func mouseExited(with event: NSEvent) { world.mouseMoved(V2(-1000, -1000)) }
    override func mouseDown(with event: NSEvent) { world.mouseDown(point(event)) }
    override func mouseDragged(with event: NSEvent) { world.mouseDragged(point(event)) }
    override func mouseUp(with event: NSEvent) { world.mouseUp(point(event)) }

    override func magnify(with event: NSEvent) {
        world.zoom(by: 1 + Float(event.magnification), around: point(event))
    }

    override func scrollWheel(with event: NSEvent) {
        if event.hasPreciseScrollingDeltas && !event.modifierFlags.contains(.command) {
            world.pan(byScreen: V2(Float(event.scrollingDeltaX), Float(event.scrollingDeltaY)))
        } else {
            let dy = Float(event.scrollingDeltaY)
            guard dy != 0 else { return }
            let step: Float = event.hasPreciseScrollingDeltas ? 1 + dy * 0.01 : (dy > 0 ? 1.1 : 1 / 1.1)
            world.zoom(by: step, around: point(event))
        }
    }

    var configMenu: ((SoftBody, NSMenu) -> Void)?
    var canvasMenu: ((V2, Island?, NSMenu) -> Void)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let (b, r) = world.menuTarget(at: world.toWorld(point(event)))
        menuBody = b
        menuRope = r
        let m = NSMenu()
        if let b {
            m.addItem(withTitle: b.title.map { "\($0)（宛先: \(b.name)）" } ?? b.name, action: nil, keyEquivalent: "").isEnabled = false
            m.addItem(.separator())
            m.addItem(withTitle: "ターミナルを開く", action: #selector(menuOpen), keyEquivalent: "").target = self
            if !b.isConductor {
                m.addItem(withTitle: "名前を変える…", action: #selector(menuRename), keyEquivalent: "").target = self
            }
            configMenu?(b, m)
            if !b.isConductor {
                m.addItem(.separator())
                m.addItem(withTitle: "削除", action: #selector(menuRemove), keyEquivalent: "").target = self
            }
            return m
        }
        if r != nil {
            let auto = m.addItem(withTitle: "承認なしで送る", action: #selector(menuToggleAuto), keyEquivalent: "")
            auto.target = self
            auto.state = r!.autoSend ? .on : .off
            m.addItem(.separator())
            m.addItem(withTitle: "矢印を外す", action: #selector(menuRemoveRope), keyEquivalent: "").target = self
            return m
        }
        let p = world.toWorld(point(event))
        canvasMenu?(p, world.islandAt(p), m)
        return m.items.isEmpty ? nil : m
    }

    @objc private func menuRename() {
        guard let b = menuBody else { return }
        let alert = NSAlert()
        alert.messageText = "スライムの名前"
        alert.informativeText = "画面に表示する名前です。メッセージの宛先（\(b.name)）は変わりません。空にすると、次の依頼から自動で付けます。"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = b.title ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "変更")
        alert.addButton(withTitle: "キャンセル")
        alert.window.initialFirstResponder = field
        guard let window else { return }
        alert.beginSheetModal(for: window) { resp in
            guard resp == .alertFirstButtonReturn else { return }
            let t = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            b.title = t.isEmpty ? nil : t
            b.titleLocked = !t.isEmpty
            b.titleFromClaude = false
            b.kick(3)
        }
    }

    @objc private func menuToggleAuto() { if let r = menuRope { r.autoSend.toggle() } }
    @objc private func menuRemove() { if let b = menuBody { world.requestRemove(b) } }
    @objc private func menuOpen() { if let b = menuBody { world.onOpenBody?(b) } }
    @objc private func menuRemoveRope() { if let r = menuRope { world.removeRope(r) } }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = Float(now - lastTime)
        lastTime = now
        let sz = V2(Float(bounds.width), Float(bounds.height))
        if sz.x > 10 && sz.y > 10 && sz != world.size { world.layout(size: sz) }
        world.update(dt: dt)
        sharedFrameClock.frame &+= 1
        let waiting = world.bodies.filter { $0.badge?.kind.needsAttention == true }.count
        let label = waiting > 0 ? "\(waiting)" : nil
        if NSApp.dockTile.badgeLabel != label { NSApp.dockTile.badgeLabel = label }
        if let c = dockCursor {
            c.set()
        } else {
            switch world.cursor {
            case .arrow: NSCursor.arrow.set()
            case .openHand: NSCursor.openHand.set()
            case .closedHand: NSCursor.closedHand.set()
            case .crosshair: NSCursor.crosshair.set()
            case .pointingHand: NSCursor.pointingHand.set()
            }
        }
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let cb = renderer.queue.makeCommandBuffer() else { return }
        let scale = Float(window?.backingScaleFactor ?? 2)
        renderer.encode(world: world, pass: pass, commandBuffer: cb, scale: scale)
        cb.present(drawable)
        cb.commit()
    }
}

struct SlimeCanvas: NSViewRepresentable {
    let world: World
    let menus: BubbleMenuBuilder
    func makeNSView(context: Context) -> SlimeMTKView {
        let v = SlimeMTKView(world: world)
        updateNSView(v, context: context)
        return v
    }
    func updateNSView(_ nsView: SlimeMTKView, context: Context) {
        let menus = menus
        nsView.configMenu = { menus.build($0, into: $1) }
        nsView.canvasMenu = { menus.buildCanvas(at: $0, island: $1, into: $2) }
    }
}

final class BubbleMenuBuilder: NSObject {
    let world: World
    let sessions: SessionManager
    let store: TemplateStore

    init(world: World, sessions: SessionManager, store: TemplateStore) {
        self.world = world
        self.sessions = sessions
        self.store = store
    }

    private final class Payload: NSObject {
        let body: SoftBody
        let apply: (SoftBody) -> Void
        init(_ body: SoftBody, _ apply: @escaping (SoftBody) -> Void) {
            self.body = body
            self.apply = apply
        }
    }

    @objc private func applyItem(_ item: NSMenuItem) {
        guard let p = item.representedObject as? Payload else { return }
        p.apply(p.body)
        p.body.kick(2.5)
    }

    private func item(_ title: String, _ body: SoftBody, on: Bool = false, enabled: Bool = true,
                      _ apply: @escaping (SoftBody) -> Void) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: #selector(applyItem(_:)), keyEquivalent: "")
        it.target = self
        it.representedObject = Payload(body, apply)
        it.state = on ? NSControl.StateValue.on : NSControl.StateValue.off
        it.isEnabled = enabled
        return it
    }

    var onPickDirectory: ((DirectoryRequest) -> Void)?

    func applyDirectory(_ path: String, for req: DirectoryRequest) {
        if let iid = req.islandId, let i = world.island(iid) {
            i.path = path
            world.onIslandsChanged?()
        } else if let pt = req.point {
            let r = CGRect(x: CGFloat(pt.x) - 300, y: CGFloat(pt.y) - 40, width: 600, height: 300)
            world.addIsland(path: path, rect: r)
        } else {
            world.addIsland(path: path)
        }
        store.noteRecent(path)
    }

    private final class DirectoryAction: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
    }

    @objc private func runDirectoryAction(_ item: NSMenuItem) {
        (item.representedObject as? DirectoryAction)?.run()
    }

    func directoryItem(_ title: String, _ req: DirectoryRequest) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: #selector(runDirectoryAction(_:)), keyEquivalent: "")
        it.target = self
        it.representedObject = DirectoryAction { [weak self] in self?.onPickDirectory?(req) }
        return it
    }

    @objc private func revealIsland(_ item: NSMenuItem) {
        if let path = item.representedObject as? String { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
    }

    @objc private func resetView() { world.resetView() }

    @objc private func deleteIsland(_ item: NSMenuItem) {
        if let iid = item.representedObject as? Int, let i = world.island(iid) { world.removeIsland(i) }
    }

    func buildCanvas(at p: V2, island: Island?, into m: NSMenu) {
        if let island {
            let head = NSMenuItem(title: (island.path as NSString).abbreviatingWithTildeInPath, action: nil, keyEquivalent: "")
            head.isEnabled = false
            m.addItem(head)
            m.addItem(.separator())
            m.addItem(directoryItem("ディレクトリを変更…", DirectoryRequest(point: p, islandId: island.id, title: "島のディレクトリを変更")))
            let reveal = NSMenuItem(title: "Finder で開く", action: #selector(revealIsland(_:)), keyEquivalent: "")
            reveal.target = self
            reveal.representedObject = island.path
            m.addItem(reveal)
            m.addItem(.separator())
            let del = NSMenuItem(title: "島を消す（スライムは残る）", action: #selector(deleteIsland(_:)), keyEquivalent: "")
            del.target = self
            del.representedObject = island.id
            m.addItem(del)
        } else {
            m.addItem(directoryItem("ここに島を作る…", DirectoryRequest(point: p, islandId: nil, title: "ここに島を作る")))
            if world.zoom != 1 || world.camera != V2(0, 0) {
                m.addItem(.separator())
                let reset = NSMenuItem(title: "表示を元に戻す（等倍）", action: #selector(resetView), keyEquivalent: "")
                reset.target = self
                m.addItem(reset)
            }
        }
    }

    func addIslandMenu(into m: NSMenu) {
        m.addItem(directoryItem("島を追加…", DirectoryRequest(point: nil, islandId: nil, title: "島を追加")))
    }

    func build(_ b: SoftBody, into m: NSMenu) {
        let cfg = sessions.existing(b.id)?.config ?? b.savedSession?.launchConfig
            ?? sessions.launchConfig(for: b, store: store)
        let started = sessions.isAlive(b.id)
        let locked = started || b.savedSession != nil
        m.addItem(.separator())
        let engineItem = NSMenuItem(title: "エンジン: Claude Code" + ((cfg.model ?? "").isEmpty ? "" : "（\(cfg.model!)）"),
                                    action: nil, keyEquivalent: "")
        engineItem.isEnabled = false
        m.addItem(engineItem)

        let dirTitle = "作業ディレクトリ: " + (cfg.workdir as NSString).abbreviatingWithTildeInPath
        if locked {
            let fixed = NSMenuItem(title: dirTitle + "（会話を引き継ぐため変更不可）", action: nil, keyEquivalent: "")
            fixed.isEnabled = false
            m.addItem(fixed)
        } else {
            m.addItem(item(dirTitle + "…", b) { body in
                if let p = chooseDirectory() { body.config.workdir = p }
            })
        }

        let sandbox = NSMenuItem(title: "サンドボックス: \(cfg.sandbox.short)", action: nil, keyEquivalent: "")
        let sm = NSMenu()
        for mode in SandboxMode.allCases {
            sm.addItem(item(mode.label, b, on: cfg.sandbox == mode) { body in
                body.config.sandbox = mode
                body.savedSession?.sandbox = mode
            })
        }
        sandbox.submenu = sm
        m.addItem(sandbox)

        let perm = NSMenuItem(title: "権限モード: " + (cfg.permissionMode.isEmpty ? "既定" : cfg.permissionMode), action: nil, keyEquivalent: "")
        let pm = NSMenu()
        for mode in PermissionModes.all {
            pm.addItem(item(mode.label, b, on: cfg.permissionMode == mode.value) { body in
                body.config.permissionMode = mode.value
                body.savedSession?.permissionMode = mode.value
            })
        }
        perm.submenu = pm
        m.addItem(perm)

        let chromeTitle: String = {
            switch cfg.chrome {
            case .none: return "既定"
            case .some(true): return "オン"
            case .some(false): return "オフ"
            }
        }()
        let chromeItem = NSMenuItem(title: "Chrome 連携: " + chromeTitle, action: nil, keyEquivalent: "")
        let cm = NSMenu()
        for (label, value) in [("既定（指定しない）", Bool?.none), ("オン（--chrome）", Bool?.some(true)), ("オフ（--no-chrome）", Bool?.some(false))] {
            cm.addItem(item(label, b, on: cfg.chrome == value) { body in
                body.config.chrome = .some(value)
                body.savedSession?.chrome = value
            })
        }
        chromeItem.submenu = cm
        m.addItem(chromeItem)

        if !b.isConductor {
            m.addItem(item("worktree を作って起動する" + (locked ? "（変更不可）" : ""), b, on: cfg.worktree, enabled: !locked) {
                $0.config.worktree = !cfg.worktree
            })
        }
        appendCommon(b, into: m, started: started)
    }

    private func appendCommon(_ b: SoftBody, into m: NSMenu, started: Bool) {
        let faceItem = NSMenuItem(title: "顔: " + b.faceStyle.label, action: nil, keyEquivalent: "")
        let fm = NSMenu()
        for style in FaceStyle.allCases {
            fm.addItem(item(style.label, b, on: b.faceStyle == style) { body in
                body.faceStyle = style
                body.face.surprise = 0.7
                body.kick(2)
            })
        }
        faceItem.submenu = fm
        m.addItem(faceItem)

        if !b.isConductor {
            let world = world
            let current = b.dressTime != nil ? b.nextCostume : b.costume
            let costumeItem = NSMenuItem(title: "着せ替え: " + (current?.label ?? "なし"), action: nil, keyEquivalent: "")
            let cm = NSMenu()
            cm.addItem(item("なし", b, on: current == nil) { body in
                if body.costume != nil || body.dressTime != nil { world.dress(body, nil) }
            })
            cm.addItem(.separator())
            for costume in Costume.allCases {
                cm.addItem(item(costume.label, b, on: current == costume) { body in
                    world.dress(body, costume)
                })
            }
            costumeItem.submenu = cm
            m.addItem(costumeItem)
        }

        let store = store, sessions = sessions, w = world
        if started {
            m.addItem(item("再起動して設定を反映（会話は引き継ぐ）", b) { body in
                sessions.restart(body, store: store)
                w.reborn(body)
            })
        } else if b.savedSession != nil {
            m.addItem(item("会話をリセット（次は新しい会話で起動）", b) { body in
                body.savedSession = nil
            })
        }
    }
}

struct ContentView: View {
    let world: World
    @ObservedObject var store: TemplateStore
    @ObservedObject var sessions: SessionManager
    @StateObject private var ui = AppState()
    @State private var menuBuilder: BubbleMenuBuilder
    @State private var liveDockWidth: CGFloat?
    @State private var dockDragStart: CGFloat?
    @State private var liveDockHeight: CGFloat?
    @State private var dockDragStartHeight: CGFloat?

    init(world: World, store: TemplateStore, sessions: SessionManager) {
        self.world = world
        self.store = store
        self.sessions = sessions
        _menuBuilder = State(initialValue: BubbleMenuBuilder(world: world, sessions: sessions, store: store))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                SlimeCanvas(world: world, menus: menuBuilder)
                    .overlay(alignment: .topLeading) {
                        FrameSyncedOverlay(world: world, clock: sharedFrameClock)
                            .allowsHitTesting(false)
                    }

                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        Spacer()
                        Button {
                            openShell()
                        } label: {
                            RoundIcon(symbol: "terminal.fill")
                        }
                        .buttonStyle(.plain)
                        .help("ターミナルを開く")
                        Button {
                            let m = NSMenu()
                            menuBuilder.addIslandMenu(into: m)
                            m.addItem(.separator())
                            let add = PlusMenuAction { open(template: store.addTemplate(), size: geo.size) }
                            let item = NSMenuItem(title: "テンプレートを追加", action: #selector(PlusMenuAction.run), keyEquivalent: "")
                            item.target = add
                            item.representedObject = add
                            m.addItem(item)
                            if let ev = NSApp.currentEvent, let view = ev.window?.contentView {
                                NSMenu.popUpContextMenu(m, with: ev, for: view)
                            }
                        } label: {
                            RoundIcon(symbol: "plus")
                        }
                        .buttonStyle(.plain)
                        .help("島やテンプレートを追加")
                        SettingsLink {
                            RoundIcon(symbol: "gearshape.fill")
                        }
                        .buttonStyle(.plain)
                        .help("設定")
                    }
                }
                .padding(18)

                if ui.openBodyId != nil || ui.editingTemplateId != nil || ui.shellOpen || ui.dirRequest != nil || ui.editor != nil {
                    Color.black.opacity(0.45)
                        .contentShape(Rectangle())
                        .onTapGesture { closePanels() }
                        .transition(.opacity)
                }

                if docked, let c = world.conductor, let s = sessions.existing(c.id) {
                    let f = dockFrame(geo.size)
                    ConductorDock(session: s, notch: Self.notch, fold: { setDocked(false, size: geo.size) })
                        .frame(width: f.width, height: f.height)
                        .padding(.leading, f.minX)
                        .padding(.top, f.minY)
                        .transition(.panelIn(anchor: UnitPoint(x: Self.pin.x / f.maxX, y: Self.pin.y / f.maxY)))
                    DockResizeHandle(axis: .horizontal, active: dockDragStartHeight != nil)
                        .frame(width: max(0, f.width - 80), height: 14)
                        .gesture(
                            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                .onChanged { v in
                                    if dockDragStartHeight == nil { dockDragStartHeight = f.height }
                                    liveDockHeight = clampDockHeight((dockDragStartHeight ?? f.height) + v.translation.height, geo.size)
                                }
                                .onEnded { _ in
                                    if let h = liveDockHeight { store.settings.conductorDockHeight = Double(h) }
                                    liveDockHeight = nil
                                    dockDragStartHeight = nil
                                }
                        )
                        .position(x: f.midX + 20, y: f.maxY)
                        .transition(.opacity)
                    DockResizeHandle(axis: .vertical, active: dockDragStart != nil)
                        .frame(width: 14, height: max(0, f.height - 80))
                        .gesture(
                            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                .onChanged { v in
                                    if dockDragStart == nil { dockDragStart = f.width }
                                    liveDockWidth = clampDockWidth((dockDragStart ?? f.width) + v.translation.width, geo.size)
                                    syncDock(geo.size)
                                }
                                .onEnded { _ in
                                    if let w = liveDockWidth { store.settings.conductorDockWidth = Double(w) }
                                    liveDockWidth = nil
                                    dockDragStart = nil
                                    syncDock(geo.size)
                                }
                        )
                        .position(x: f.maxX, y: f.midY + 40)
                        .transition(.opacity)
                }

                // ターミナルとファイルは並べて出せる。両方あるときはターミナルが左半分、ファイルが右半分。
                HStack(spacing: 16) {
                    if let id = ui.openBodyId, let s = sessions.existing(id) {
                        TerminalPanel(session: s, title: world.body(id)?.title, close: closeTerminal,
                                      openShell: { toggleSideShell(id, s.currentDirectory) })
                            .trackPanelFrame(.terminal, in: ui)
                            .transition(.panelIn(anchor: ui.anchor))
                            .id(id)
                    } else if ui.shellOpen, let s = sessions.shell {
                        ShellPanel(session: s, close: closeTerminal)
                            .trackPanelFrame(.terminal, in: ui)
                            .transition(.panelIn(anchor: .bottomTrailing))
                    }
                    if let doc = ui.editor {
                        MarkdownPanel(document: doc, close: closeEditor)
                            .trackPanelFrame(.editor, in: ui)
                            .transition(.panelIn(anchor: .trailing))
                            .id(ObjectIdentifier(doc))
                    } else if let id = ui.sideShellFor, id == ui.openBodyId, let s = sessions.bodyShells[id] {
                        ShellPanel(session: s, close: closeSideShell)
                            .trackPanelFrame(.editor, in: ui)
                            .transition(.panelIn(anchor: .trailing))
                            .id("side-shell-\(id)")
                    }
                }
                .padding(.leading, docked ? dockInset(geo.size) + 16 : max(40, geo.size.width * 0.06))
                .padding(.trailing, max(40, geo.size.width * 0.06))
                .padding(.top, 100)
                .padding(.bottom, 40)

                if let tid = ui.editingTemplateId {
                    TemplatePanel(store: store, id: tid, close: closePanels)
                        .frame(maxWidth: 860)
                        .padding(.top, 100)
                        .padding(.bottom, 40)
                        .padding(.horizontal, 40)
                        .frame(maxWidth: .infinity)
                        .padding(.leading, dockInset(geo.size))
                        .transition(.panel(anchor: ui.anchor))
                        .id(tid)
                }

                if let req = ui.dirRequest {
                    DirectoryPicker(title: req.title, recent: store.settings.recentDirs ?? [],
                                    existing: Set(world.islands.map(\.path)),
                                    choose: { path in
                                        menuBuilder.applyDirectory(path, for: req)
                                        closePanels()
                                    },
                                    browse: {
                                        if let path = chooseDirectory() {
                                            menuBuilder.applyDirectory(path, for: req)
                                            closePanels()
                                        }
                                    },
                                    close: closePanels)
                        .frame(width: 660, height: min(560, geo.size.height - 160))
                        .padding(.top, 100)
                        .padding(.bottom, 40)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .padding(.leading, dockInset(geo.size))
                        .transition(.panel(anchor: ui.anchor))
                }

                SummonLayer(world: world, clock: sharedFrameClock)

                ForEach(ui.ghosts) { PanelGhostView(ghost: $0) }
            }
            .background(WindowReader { w in
                ui.window = w
                w?.contentMinSize = NSSize(width: 760, height: 520)
            })
            .onAppear { wire(size: geo.size) }
            .onChange(of: geo.size) { _, s in wire(size: s) }
        }
        .ignoresSafeArea()
        .background(Color(red: 0.05, green: 0.055, blue: 0.08))
        .onReceive(store.$templates) { list in
            world.syncTemplates(list.map(\.runtime))
            if let tid = ui.editingTemplateId, !list.contains(where: { $0.id == tid }) { ui.editingTemplateId = nil }
        }
    }

    private static let pin = CGPoint(x: 80, y: 140)
    private static let dockOrigin = CGPoint(x: 18, y: 112)
    private static let notch = Notch(center: CGPoint(x: pin.x - dockOrigin.x, y: pin.y - dockOrigin.y), radius: 78)

    private var docked: Bool { store.settings.conductorDocked ?? true }

    private func clampDockWidth(_ w: CGFloat, _ size: CGSize) -> CGFloat {
        min(max(w, 320), max(320, size.width - Self.dockOrigin.x - 360))
    }

    private func clampDockHeight(_ h: CGFloat, _ size: CGSize) -> CGFloat {
        let full = max(0, size.height - Self.dockOrigin.y - 14)
        let least = Self.notch.center.y + Self.notch.radius + 200
        return min(max(h, least), full)
    }

    private func dockFrame(_ size: CGSize) -> CGRect {
        let want = liveDockWidth ?? store.settings.conductorDockWidth.map { CGFloat($0) } ?? min(520, max(380, size.width * 0.32))
        let wantH = liveDockHeight ?? store.settings.conductorDockHeight.map { CGFloat($0) } ?? .infinity
        return CGRect(x: Self.dockOrigin.x, y: Self.dockOrigin.y, width: clampDockWidth(want, size),
                      height: clampDockHeight(wantH, size))
    }

    private func dockInset(_ size: CGSize) -> CGFloat { docked ? dockFrame(size).maxX + 10 : 0 }

    private func syncDock(_ size: CGSize) {
        world.setDock(inset: Float(dockInset(size)), pin: V2(Float(Self.pin.x), Float(Self.pin.y)))
    }

    private func setDocked(_ on: Bool, size: CGSize) {
        guard let c = world.conductor else { return }
        if on { sessions.start(c, store: store) }
        guard on != docked else {
            if on, let v = sessions.existing(c.id)?.nsView { v.window?.makeFirstResponder(v) }
            return
        }
        world.cancelInteraction()
        dockCursor = nil
        let f = dockFrame(size)
        var ghost: PanelGhost?
        if !on, let image = snapshotPanel(in: ui.window, rect: f) {
            ghost = PanelGhost(image: image, frame: f,
                               anchor: UnitPoint(x: (Self.pin.x - f.minX) / f.width, y: (Self.pin.y - f.minY) / f.height),
                               shrink: 0.94, notch: Self.notch)
        }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { store.settings.conductorDocked = on }
        syncDock(size)
        DispatchQueue.main.asyncAfter(deadline: .now() + (on ? 0.05 : 0.22)) { c.kick(on ? 3 : 5) }
        guard let ghost else { return }
        ui.ghosts.append(ghost)
        DispatchQueue.main.async {
            withAnimation(.easeIn(duration: 0.24)) {
                for i in ui.ghosts.indices where ui.ghosts[i].id == ghost.id { ui.ghosts[i].p = 1 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { ui.ghosts.removeAll { $0.id == ghost.id } }
        }
    }

    private func anchor(_ p: V2, _ size: CGSize) -> UnitPoint {
        UnitPoint(x: CGFloat(p.x) / max(size.width, 1), y: CGFloat(p.y) / max(size.height, 1))
    }

    private func open(template id: String, size: CGSize) {
        world.cancelInteraction()
        if let l = world.lump(id) { ui.anchor = anchor(l.com, size) } else { ui.anchor = .top }
        changePanels {
            ui.openBodyId = nil
            ui.shellOpen = false
            ui.editor = nil
            ui.dirRequest = nil
            ui.editingTemplateId = id
        }
    }

    private func openShell() {
        world.cancelInteraction()
        _ = sessions.shellSession(workdir: store.settings.defaultWorkdir)
        changePanels {
            ui.openBodyId = nil
            ui.editingTemplateId = nil
            ui.dirRequest = nil
            ui.shellOpen = true
        }
    }

    private func openMarkdown(_ url: URL) throws {
        if let doc = ui.editor, doc.url == url.resolvingSymlinksInPath() { return }
        let doc = try MarkdownDocument(url: url)
        world.cancelInteraction()
        changePanels {
            ui.editingTemplateId = nil
            ui.dirRequest = nil
            ui.sideShellFor = nil
            ui.editor = doc
        }
    }

    private func toggleSideShell(_ id: Int, _ dir: String) {
        if ui.sideShellFor == id && ui.editor == nil {
            closeSideShell()
            return
        }
        _ = sessions.bodyShell(id, workdir: dir)
        changePanels {
            ui.editor = nil
            ui.sideShellFor = id
        }
    }

    private func closeSideShell() {
        changePanels(.spring(response: 0.36, dampingFraction: 0.9)) { ui.sideShellFor = nil }
    }

    private func confirmOpen(_ b: SoftBody, _ url: URL) {
        if let doc = ui.editor, doc.url == url.resolvingSymlinksInPath() { return }
        ui.openRequests.append((b, url))
        b.kick(3)
        NSApp.requestUserAttention(.informationalRequest)
        if ui.openRequests.count == 1 { askNextOpen() }
    }

    private func askNextOpen() {
        guard let (b, url) = ui.openRequests.first else { return }
        guard let window = ui.window ?? NSApp.keyWindow ?? NSApp.windows.first else {
            ui.openRequests.removeAll()
            return
        }
        let alert = NSAlert()
        alert.messageText = "「\(b.displayName)」がファイルを見てほしいそうです"
        alert.informativeText = "「\(url.lastPathComponent)」を開きますか？\n\((url.path as NSString).abbreviatingWithTildeInPath)"
        alert.addButton(withTitle: "開く")
        alert.addButton(withTitle: "開かない")
        alert.beginSheetModal(for: window) { resp in
            ui.openRequests.removeFirst()
            if resp == .alertFirstButtonReturn {
                do {
                    try openMarkdown(url)
                } catch {
                    b.speech = Speech(text: "「\(url.lastPathComponent)」を開けませんでした", time: world.time)
                }
            }
            DispatchQueue.main.async { askNextOpen() }
        }
    }

    private func closePanels() {
        let bodyId = ui.openBodyId
        let templateId = ui.editingTemplateId
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            if let id = bodyId, let b = world.body(id) {
                b.kick(3.5)
                for k in 0..<b.n { b.v[k] += norm(b.x[k] - b.com) * 140 }
            }
            if let tid = templateId { world.lump(tid)?.kick(3) }
        }
        changePanels(.spring(response: 0.36, dampingFraction: 0.9)) {
            ui.openBodyId = nil
            ui.editingTemplateId = nil
            ui.shellOpen = false
            ui.editor = nil
            ui.dirRequest = nil
        }
    }

    /// ターミナルだけを閉じる。ファイルを開いていれば、それが画面いっぱいに広がる。
    private func closeTerminal() {
        let bodyId = ui.openBodyId
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            if let id = bodyId, let b = world.body(id) {
                b.kick(3.5)
                for k in 0..<b.n { b.v[k] += norm(b.x[k] - b.com) * 140 }
            }
        }
        changePanels(.spring(response: 0.36, dampingFraction: 0.9)) {
            ui.openBodyId = nil
            ui.shellOpen = false
        }
    }

    /// ファイルだけを閉じる（保存してから閉じる）。
    private func closeEditor() {
        changePanels(.spring(response: 0.36, dampingFraction: 0.9)) { ui.editor = nil }
    }

    /// いま出ているターミナルとファイルのパネルを見分ける値。変わったら前のパネルは閉じたことになる。
    private func panelIdentity(_ slot: PanelSlot) -> AnyHashable? {
        switch slot {
        case .terminal:
            if let id = ui.openBodyId, sessions.existing(id) != nil { return "body-\(id)" }
            if ui.shellOpen, sessions.shell != nil { return "shell" }
            return nil
        case .editor:
            if let doc = ui.editor { return ObjectIdentifier(doc) }
            if let id = ui.sideShellFor, id == ui.openBodyId, sessions.bodyShells[id] != nil { return "side-shell-\(id)" }
            return nil
        }
    }

    /// 閉じたパネルが縮んでいく先（ウィンドウの座標）。
    private func ghostTarget(_ slot: PanelSlot, frame: CGRect) -> CGPoint {
        switch slot {
        case .terminal:
            if let id = ui.openBodyId, let b = world.body(id) {
                let p = world.toScreen(b.com)
                return CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))
            }
            let size = ui.window?.contentView?.bounds.size ?? CGSize(width: frame.maxX, height: frame.maxY)
            return CGPoint(x: size.width - 60, y: size.height - 30)
        case .editor:
            return CGPoint(x: frame.maxX - 30, y: frame.minY + 28)
        }
    }

    /// パネルの出し入れをまとめて行う。ターミナルとファイルのパネルが閉じたら、写しを縮めながら消す。
    private func changePanels(_ animation: Animation = .spring(response: 0.42, dampingFraction: 0.8), _ change: () -> Void) {
        var closing: [(PanelSlot, AnyHashable, NSImage?, CGRect, CGPoint)] = []
        for slot in [PanelSlot.terminal, .editor] {
            guard let id = panelIdentity(slot), let frame = ui.panelFrames[slot] else { continue }
            closing.append((slot, id, snapshotPanel(in: ui.window, rect: frame), frame, ghostTarget(slot, frame: frame)))
        }
        withAnimation(animation) { change() }
        var added: [UUID] = []
        for (slot, id, image, frame, target) in closing where panelIdentity(slot) != id {
            guard let image else { continue }
            let anchor = UnitPoint(x: (target.x - frame.minX) / frame.width, y: (target.y - frame.minY) / frame.height)
            let g = PanelGhost(image: image, frame: frame, anchor: anchor)
            ui.ghosts.append(g)
            added.append(g.id)
        }
        guard !added.isEmpty else { return }
        DispatchQueue.main.async {
            withAnimation(.easeIn(duration: 0.22)) {
                for i in ui.ghosts.indices where added.contains(ui.ghosts[i].id) { ui.ghosts[i].p = 1 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                ui.ghosts.removeAll { added.contains($0.id) }
            }
        }
    }

    private func openDirectoryPicker(_ req: DirectoryRequest, size: CGSize) {
        world.cancelInteraction()
        ui.anchor = req.point.map { anchor(world.toScreen($0), size) } ?? .bottomTrailing
        changePanels {
            ui.openBodyId = nil
            ui.editingTemplateId = nil
            ui.shellOpen = false
            ui.editor = nil
            ui.dirRequest = req
        }
    }

    private func wire(size: CGSize) {
        let sessions = sessions
        let store = store
        let world = world
        syncDock(size)
        let bridge = FactoryBridge(world: world, sessions: sessions, store: store)
        sharedHookServer?.handler = { bridge.handle(token: $0, event: $1, body: $2, respond: $3) }
        let mcp = FactoryMCP(world: world, sessions: sessions, store: store)
        mcp.openFile = { confirmOpen($0, $1) }
        sharedHookServer?.mcpHandler = { mcp.handle(token: $0, method: $1, body: $2, reply: $3) }
        sessions.locationResolver = { b in
            if let i = world.islandAt(b.com) { return i.path }
            if let h = b.homeTarget, let i = world.islandAt(h) { return i.path }
            for up in world.incoming(b.id) {
                if let w = sessions.existing(up.id)?.config.workdir ?? up.config.workdir ?? world.islandAt(up.com)?.path { return w }
            }
            return nil
        }
        sessions.renameIfTaken = { b, taken in
            b.name = world.uniqueName(b.name, avoiding: taken, except: b)
        }
        sessions.onStarted = { s in
            if !s.isConductor { store.noteRecent(s.workdir) }
        }
        world.onIslandsChanged = { store.settings.islands = world.islands.map(\.model) }
        if !world.islandsLoaded {
            world.islandsLoaded = true
            for m in store.settings.islands ?? [] {
                world.addIsland(path: m.path, rect: CGRect(x: CGFloat(m.x), y: CGFloat(m.y), width: CGFloat(m.w), height: CGFloat(m.h)))
            }
            let canvas = CanvasStore(store: store)
            if let saved = canvas.load() { CanvasStore.restore(saved, into: world) }
            bridge.preloadContext(world.bodies)
            if docked, let c = world.conductor { sessions.start(c, store: store) }
            sharedSaveCanvas = { canvas.save(world: world) }
            Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in canvas.save(world: world) }
        }
        world.launchInfoProvider = { b in
            let running = sessions.existing(b.id)
            let cfg = running?.config ?? b.savedSession?.launchConfig ?? sessions.launchConfig(for: b, store: store)
            var mismatch = false
            if running != nil || b.savedSession != nil, !b.isConductor, let i = world.islandAt(b.com), i.path != cfg.workdir { mismatch = true }
            return ((cfg.workdir as NSString).lastPathComponent, cfg.sandbox, cfg.worktree, mismatch)
        }
        world.sessionTitleProvider = { id in
            guard let t = sessions.existing(id)?.title else { return nil }
            let cleaned = String(t.drop { !($0.isLetter || $0.isNumber) }).trimmingCharacters(in: .whitespaces)
            return cleaned.isEmpty || cleaned == "Claude Code" ? nil : cleaned
        }
        world.sessionStateProvider = { sessions.state($0) }
        world.shouldConfirmRemove = { sessions.isAlive($0.id) }
        world.onRemoved = { sessions.terminate($0.id) }
        world.onBadge = { b, badge in
            guard badge.kind.needsAttention, !NSApp.isActive else { return }
            NSApp.requestUserAttention(.informationalRequest)
            let text = badge.summary.isEmpty ? badge.kind.label : badge.summary
            let esc: (String) -> String = { $0.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
            let script = "display notification \"\(esc(text))\" with title \"\(badge.kind.emoji) \(esc(b.name))\" subtitle \"\(esc(badge.kind.label))\""
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script]
            try? p.run()
        }
        world.onOpenBody = { b in
            b.speech = nil
            world.releaseQuestions(b)
            if let badge = b.badge, !badge.kind.needsAttention { world.clearBadge(b) }
            if b.isConductor {
                setDocked(!docked, size: size)
                return
            }
            guard sessions.start(b, store: store) else { return }
            world.cancelInteraction()
            world.mouse = V2(-1000, -1000)
            ui.anchor = anchor(world.toScreen(b.com), size)
            changePanels {
                ui.editingTemplateId = nil
                ui.shellOpen = false
                ui.dirRequest = nil
                ui.openBodyId = b.id
            }
        }
        world.onEditTemplate = { id in open(template: id, size: size) }
        menuBuilder.onPickDirectory = { req in openDirectoryPicker(req, size: size) }
        world.onConfirmRemove = { b in
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "「\(b.name)」を削除しますか？"
                alert.informativeText = "このスライムで動いている Claude Code のセッションを終了します。"
                alert.addButton(withTitle: "セッションを終了して削除")
                alert.addButton(withTitle: "キャンセル")
                alert.alertStyle = .warning
                guard let window = NSApp.keyWindow ?? NSApp.windows.first else { return }
                alert.beginSheetModal(for: window) { resp in
                    if resp == .alertFirstButtonReturn {
                        sessions.terminate(b.id)
                        world.remove(b)
                    }
                }
            }
        }
    }
}

struct RoundIcon: View {
    let symbol: String
    @State private var hover = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white.opacity(hover ? 1 : 0.75))
            .frame(width: 38, height: 38)
            .background(
                Circle()
                    .fill(LinearGradient(colors: [.white.opacity(hover ? 0.22 : 0.14), .white.opacity(0.04)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
            )
            .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
            .scaleEffect(hover ? 1.08 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hover)
            .onHover { hover = $0 }
    }
}

final class PlusMenuAction: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func run() { action() }
}

private struct SuckIn: ViewModifier {
    let p: CGFloat
    let anchor: UnitPoint

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: 1 - 0.96 * pow(p, 0.75), y: 1 - 0.88 * pow(p, 1.5), anchor: anchor)
            .blur(radius: 8 * p)
            .opacity(Double(1 - p * p))
    }
}

extension AnyTransition {
    static func panel(anchor: UnitPoint) -> AnyTransition {
        .asymmetric(insertion: .scale(scale: 0.15, anchor: anchor).combined(with: .opacity),
                    removal: .modifier(active: SuckIn(p: 1, anchor: anchor), identity: SuckIn(p: 0, anchor: anchor)))
    }
}
