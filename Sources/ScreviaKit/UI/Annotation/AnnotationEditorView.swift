import AppKit
import SwiftUI

struct AnnotationEditorView: View {
    @Environment(\.screviaAccent) private var accent
    let image: NSImage
    let previewImage: NSImage
    let initialStyle: AnnotationStyle
    /// The file Save replaces, when this is a saved edit opened again.
    let replacingFileName: String?
    let onStyleChange: (AnnotationStyle) -> Void
    let onColorFormatChange: (ColorCodeFormat) -> Void
    /// Get the flattened image and the document it came from, so the edit
    /// can be opened again.
    let onSave: (NSImage, AnnotationDocument) -> Void
    let onSaveAs: (NSImage, AnnotationDocument) -> Void
    let onCopy: (NSImage) -> Void
    let onCopyText: (NSImage) -> Void
    /// Gets a picked colour and its format to put on the clipboard.
    let onCopyColor: (AnnotationColor, ColorCodeFormat) -> Void
    /// The image on the clipboard, if there is one, for Paste.
    let onReadClipboardImage: () -> NSImage?
    /// Asks for an image file and hands it over, for Insert Image.
    let onChooseImage: (@escaping (NSImage) -> Void) -> Void
    /// Finds sensitive regions on-device for Auto Blur.
    let onDetectSensitiveRegions: (CGImage) async throws -> [SensitiveRegion]
    /// Shows a brief toast notice (message, SF Symbol name).
    let onNotice: (String, String) -> Void
    /// Presents an error that happened during an asynchronous editor action.
    let onError: (any Error) -> Void

    @State private var selectedTool: AnnotationTool = .rectangle
    @State private var document: AnnotationDocument
    @State private var undoStack: [AnnotationDocument] = []
    @State private var redoStack: [AnnotationDocument] = []
    @State private var zoomScale: CGFloat = 1
    @State private var selection: Set<Annotation.ID> = []
    @State private var style: AnnotationStyle
    @State private var isEditingText = false
    /// The image turned as the document says, which is what is shown,
    /// sized and sampled; export turns the original itself.
    @State private var shown: ShownImage
    @State private var displayScale: CGFloat = 1
    @State private var isPickingColor = false
    /// The colour under the pointer, while it is over the image.
    @State private var hoverColor: AnnotationColor?
    @State private var colorFormat: ColorCodeFormat
    @State private var isAutoBlurring = false
    @State private var autoBlurTask: Task<Void, Never>?

    init(
        image: NSImage,
        previewImage: NSImage,
        initialStyle: AnnotationStyle,
        initialColorFormat: ColorCodeFormat = .hex,
        initialDocument: AnnotationDocument = AnnotationDocument(),
        replacingFileName: String? = nil,
        onStyleChange: @escaping (AnnotationStyle) -> Void,
        onColorFormatChange: @escaping (ColorCodeFormat) -> Void = { _ in },
        onSave: @escaping (NSImage, AnnotationDocument) -> Void,
        onSaveAs: @escaping (NSImage, AnnotationDocument) -> Void,
        onCopy: @escaping (NSImage) -> Void,
        onCopyText: @escaping (NSImage) -> Void,
        onCopyColor: @escaping (AnnotationColor, ColorCodeFormat) -> Void,
        onReadClipboardImage: @escaping () -> NSImage? = { nil },
        onChooseImage: @escaping (@escaping (NSImage) -> Void) -> Void = { _ in },
        onDetectSensitiveRegions: @escaping (CGImage) async throws -> [SensitiveRegion] = {
            try await SensitiveRegionDetector.detect(in: $0)
        },
        onNotice: @escaping (String, String) -> Void = { _, _ in },
        onError: @escaping (any Error) -> Void = { _ in }
    ) {
        self.image = image
        self.previewImage = previewImage
        self.initialStyle = initialStyle
        self.replacingFileName = replacingFileName
        self.onStyleChange = onStyleChange
        self.onColorFormatChange = onColorFormatChange
        _colorFormat = State(initialValue: initialColorFormat)
        self.onSave = onSave
        self.onSaveAs = onSaveAs
        self.onCopy = onCopy
        self.onCopyText = onCopyText
        self.onCopyColor = onCopyColor
        self.onReadClipboardImage = onReadClipboardImage
        self.onChooseImage = onChooseImage
        self.onDetectSensitiveRegions = onDetectSensitiveRegions
        self.onNotice = onNotice
        self.onError = onError
        _shown = State(initialValue: ShownImage(original: image, preview: previewImage, orientation: initialDocument.orientation))
        _style = State(initialValue: initialStyle)
        _document = State(initialValue: initialDocument)
    }

    private var singleSelectedAnnotation: Annotation? {
        guard selection.count == 1, let id = selection.first else {
            return nil
        }
        return document.annotations.first { $0.id == id }
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            styleBar
            Divider()

            AnnotationCanvas(
                image: shown.preview,
                imageSize: shown.image.size,
                selectedTool: $selectedTool,
                style: style,
                document: $document,
                selection: $selection,
                zoomScale: $zoomScale,
                isEditingText: $isEditingText,
                displayScale: $displayScale,
                isPickingColor: isPickingColor,
                onRecordUndo: recordUndo,
                onHover: { point in
                    hoverColor = point.flatMap { shown.reader?.color(at: $0) }
                },
                onPickColor: pickColor(in:),
                colorAround: { shown.reader?.colorAround($0) }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .underPageBackgroundColor))

            Divider()
            footer
        }
        .frame(minWidth: 820, minHeight: 520)
        .onChange(of: document.orientation) { _, orientation in
            shown = ShownImage(original: image, preview: previewImage, orientation: orientation)
        }
        .onDisappear {
            autoBlurTask?.cancel()
            autoBlurTask = nil
        }
    }

    // MARK: - Edits

    private func recordUndo(_ before: AnnotationDocument) {
        undoStack.append(before)
        redoStack.removeAll()
    }

    /// Applies `edit` to `document` as one undoable step.
    private func change(_ edit: (inout AnnotationDocument) -> Void) {
        let before = document
        edit(&document)
        if document != before {
            recordUndo(before)
        }
        dropStaleSelection()
    }

    // Undo/redo live here rather than inline in the buttons so the toolbar
    // and the ⌘Z / ⇧⌘Z shortcuts drive the same code path.
    private func performUndo() {
        guard let previous = undoStack.popLast() else {
            return
        }
        redoStack.append(document)
        document = previous
        dropStaleSelection()
    }

    private func performRedo() {
        guard let next = redoStack.popLast() else {
            return
        }
        undoStack.append(document)
        document = next
        dropStaleSelection()
    }

    private func deleteSelection() {
        guard !selection.isEmpty else {
            return
        }
        let ids = selection
        change { $0.annotations.removeAll { ids.contains($0.id) } }
    }

    private func deleteAll() {
        change { $0.annotations.removeAll() }
    }

    /// Copies land slightly down and to the right, where they are visibly
    /// separate shapes, and become the selection.
    private func duplicateSelection() {
        let originals = document.annotations.filter { selection.contains($0.id) }
        guard !originals.isEmpty else {
            return
        }
        let copies = originals.map { original -> Annotation in
            var copy = original.duplicated().moved(by: CGVector(dx: 0.02, dy: 0.02), within: document.crop)
            if copy.tool == .eraser {
                // Sitting elsewhere, it covers with the colour around it there.
                copy.style.fillColor = shown.reader?.colorAround(copy.bounds) ?? copy.style.fillColor
            }
            return copy
        }
        change { $0.annotations.append(contentsOf: copies) }
        selection = Set(copies.map(\.id))
    }

    /// A style change becomes the style for new annotations and, when
    /// annotations are selected, changes that one setting on them too.
    private func applyStyle(_ edit: @escaping (inout AnnotationStyle) -> Void) {
        edit(&style)
        onStyleChange(style)

        guard !selection.isEmpty else {
            return
        }
        let ids = selection
        let imageSize = shown.image.size
        change { document in
            for index in document.annotations.indices where ids.contains(document.annotations[index].id) {
                edit(&document.annotations[index].style)
                document.annotations[index] = AnnotationRenderer.fitted(document.annotations[index], imageSize: imageSize)
            }
        }
    }

    /// Finds sensitive text and faces on-device and covers each visible region
    /// with a normal blur annotation in one undoable step.
    private func performAutoBlur() {
        guard !isAutoBlurring else {
            return
        }
        guard let cgImage = shown.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            onNotice(L10n.text("toast.autoBlurNone"), "eye.slash")
            return
        }

        let orientationAtStart = document.orientation
        let detect = onDetectSensitiveRegions
        isAutoBlurring = true
        autoBlurTask = Task {
            defer {
                isAutoBlurring = false
                autoBlurTask = nil
            }
            do {
                let regions = try await detect(cgImage)
                guard !Task.isCancelled, document.orientation == orientationAtStart else {
                    return
                }
                let visibleRects = regions.compactMap { region -> CGRect? in
                    let clipped = region.rect.intersection(document.crop)
                    guard !clipped.isNull, clipped.width > 0.001, clipped.height > 0.001 else {
                        return nil
                    }
                    return clipped
                }
                guard !visibleRects.isEmpty else {
                    onNotice(L10n.text("toast.autoBlurNone"), "eye.slash")
                    return
                }
                let added = visibleRects.map { rect in
                    Annotation(
                        tool: .blur,
                        start: CGPoint(x: rect.minX, y: rect.minY),
                        end: CGPoint(x: rect.maxX, y: rect.maxY),
                        style: style
                    )
                }
                change { $0.annotations.append(contentsOf: added) }
                selection = Set(added.map(\.id))
                selectedTool = .select
                onNotice(
                    L10n.format(
                        added.count == 1 ? "toast.autoBlurOne" : "toast.autoBlurMany",
                        added.count
                    ),
                    "eye.slash"
                )
            } catch {
                guard !Task.isCancelled else {
                    return
                }
                Log.ui.error("Auto blur failed: \(error.localizedDescription, privacy: .public)")
                onError(error)
            }
        }
    }

    /// The eyedropper: the colour at a point, or an area's average, becomes
    /// the colour for new annotations and the selected one, like a swatch,
    /// and is copied, as Shottr's picker copies.
    private func pickColor(in area: CGRect) {
        isPickingColor = false
        let picked = area.isEmpty ? shown.reader?.color(at: area.origin) : shown.reader?.averageColor(in: area)
        guard let picked else {
            return
        }
        applyStyle { $0.color = picked }
        onCopyColor(picked, colorFormat)
    }

    // MARK: - Inserting

    private func pasteImage() {
        if let picture = onReadClipboardImage() {
            insert(picture)
        }
    }

    /// Puts `picture` in the middle of what is visible, at its own size in
    /// points unless that would cover more than most of it, and selects it
    /// so it can be moved straight away.
    private func insert(_ picture: NSImage) {
        guard
            let cgImage = picture.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let data = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]),
            shown.image.size.width > 0, shown.image.size.height > 0
        else {
            return
        }
        let imageSize = shown.image.size
        let crop = document.crop
        let visible = CGSize(width: imageSize.width * crop.width, height: imageSize.height * crop.height)
        let shrink = min(1, visible.width * 0.6 / max(picture.size.width, 1), visible.height * 0.6 / max(picture.size.height, 1))
        let size = CGSize(
            width: picture.size.width * shrink / imageSize.width,
            height: picture.size.height * shrink / imageSize.height
        )
        let inserted = Annotation(
            tool: .image,
            start: CGPoint(x: crop.midX - size.width / 2, y: crop.midY - size.height / 2),
            end: CGPoint(x: crop.midX + size.width / 2, y: crop.midY + size.height / 2),
            imageData: data,
            style: style
        )
        change { $0.annotations.append(inserted) }
        selection = [inserted.id]
        selectedTool = .select
    }

    private func placeSticker(_ sticker: String) {
        var stickerStyle = style
        stickerStyle.textAppearance = .plain
        stickerStyle.fontSize = 48
        stickerStyle.hasShadow = false
        let crop = document.crop
        var placed = AnnotationRenderer.fitted(
            Annotation(tool: .text, start: CGPoint(x: crop.midX, y: crop.midY), end: CGPoint(x: crop.midX, y: crop.midY), text: sticker, style: stickerStyle),
            imageSize: shown.image.size
        )
        placed = placed.moved(by: CGVector(dx: -placed.bounds.width / 2, dy: -placed.bounds.height / 2), within: crop)
        change { $0.annotations.append(placed) }
        selection = [placed.id]
        selectedTool = .select
    }

    private func reorder(_ move: StackingMove) {
        guard selection.count == 1, let id = selection.first else {
            return
        }
        change { $0.move(id, move) }
    }

    private func dropStaleSelection() {
        let valid = Set(document.annotations.map(\.id))
        selection.formIntersection(valid)
    }

    // MARK: - Bars

    private var toolbar: some View {
        HStack(spacing: 6) {
            ForEach(AnnotationTool.toolbar) { tool in
                Button {
                    selectedTool = tool
                } label: {
                    Label(tool.title, systemImage: tool.symbolName)
                        .labelStyle(.iconOnly)
                        .frame(width: 30, height: 28)
                }
                .buttonStyle(.borderless)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(selectedTool == tool ? accent.opacity(0.18) : .clear)
                )
                .help("\(tool.title)\n\(tool.usage)")
            }

            Divider()
                .frame(height: 22)
                .padding(.horizontal, 4)

            // Undo, redo, duplicate and delete are disabled while typing: a
            // shortcut on a button fires even when a text field has focus,
            // and would act on the document instead of the text.
            iconButton("arrow.uturn.backward", action: performUndo)
                .disabled(undoStack.isEmpty || isEditingText)
                .keyboardShortcut("z", modifiers: [.command])
                .help("\(L10n.text("app.undo"))  ⌘Z")

            iconButton("arrow.uturn.forward", action: performRedo)
                .disabled(redoStack.isEmpty || isEditingText)
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .help("\(L10n.text("app.redo"))  ⇧⌘Z")

            Divider()
                .frame(height: 22)
                .padding(.horizontal, 4)

            iconButton("plus.square.on.square", action: duplicateSelection)
                .disabled(selection.isEmpty || isEditingText)
                .keyboardShortcut("d", modifiers: [.command])
                .help("\(L10n.text("annotation.duplicate"))  ⌘D")

            iconButton("trash", action: deleteSelection)
                .disabled(selection.isEmpty || isEditingText)
                .keyboardShortcut(.delete, modifiers: [])
                .help("\(L10n.text("annotation.delete"))  ⌫")

            Menu {
                Button(L10n.text("annotation.insertImage"), systemImage: "photo.badge.plus") {
                    onChooseImage(insert)
                }
                Button(L10n.text("annotation.pasteImage"), systemImage: "doc.on.clipboard", action: pasteImage)

                Divider()

                Button(L10n.text("annotation.bringToFront"), action: { reorder(.front) })
                Button(L10n.text("annotation.bringForward"), action: { reorder(.forward) })
                Button(L10n.text("annotation.sendBackward"), action: { reorder(.backward) })
                Button(L10n.text("annotation.sendToBack"), action: { reorder(.back) })

                Divider()

                Button(L10n.text("annotation.deleteAll"), role: .destructive, action: deleteAll)
                    .disabled(document.annotations.isEmpty)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L10n.text("annotation.more"))

            Divider()
                .frame(height: 22)
                .padding(.horizontal, 4)

            autoBlurButton

            imageMenu

            effectsMenu

            stickerMenu

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(hiddenShortcuts)
    }

    private var styleBar: some View {
        HStack {
            AnnotationStyleBar(
                style: singleSelectedAnnotation?.style ?? style,
                // Live Text shows its hint even with a shape still selected.
                tool: selectedTool == .liveText ? .liveText : (singleSelectedAnnotation?.tool ?? selectedTool),
                isAutoBlurring: isAutoBlurring,
                onChange: applyStyle,
                onAutoBlur: { performAutoBlur() }
            )

            Spacer(minLength: 12)

            zoomControls
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(minHeight: 40)
    }

    private var autoBlurButton: some View {
        Button {
            performAutoBlur()
        } label: {
            Group {
                if isAutoBlurring {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Label(L10n.text("annotation.autoBlur"), systemImage: "wand.and.sparkles")
                        .labelStyle(.iconOnly)
                }
            }
            .frame(width: 30, height: 28)
        }
        .buttonStyle(.borderless)
        .disabled(isAutoBlurring || isEditingText)
        .keyboardShortcut("b", modifiers: [.command, .shift])
        .help("\(L10n.text("annotation.autoBlur"))  ⇧⌘B\n\(L10n.text("annotation.autoBlur.usage"))")
    }

    /// Menu items' shortcuts work only while the menu is open, so these sit
    /// on buttons that are always there, unseen.
    private var hiddenShortcuts: some View {
        Group {
            Button("", action: pasteImage)
                .keyboardShortcut("v", modifiers: [.command])
            Button("", action: { reorder(.front) })
                .keyboardShortcut("]", modifiers: [.command, .shift])
            Button("", action: { reorder(.forward) })
                .keyboardShortcut("]", modifiers: [.command])
            Button("", action: { reorder(.backward) })
                .keyboardShortcut("[", modifiers: [.command])
            Button("", action: { reorder(.back) })
                .keyboardShortcut("[", modifiers: [.command, .shift])
        }
        // ⌘V and the brackets belong to the text field while typing.
        .disabled(isEditingText || selectedTool == .liveText)
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    private static let stickers = ["👍", "👎", "👉", "👀", "❤️", "⭐️", "✅", "❌", "⚠️", "❓", "💡", "🔥", "🎉", "😀", "😢", "🙏"]

    /// Emoji placed as large plain text, so they size like any label.
    private var stickerMenu: some View {
        Menu {
            ForEach(Self.stickers, id: \.self) { sticker in
                Button(sticker) {
                    placeSticker(sticker)
                }
            }
        } label: {
            Label(L10n.text("annotation.stickers"), systemImage: "face.smiling")
                .labelStyle(.iconOnly)
                .frame(width: 30, height: 28)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("\(L10n.text("annotation.stickers"))\n\(L10n.text("annotation.stickersUsage"))")
    }

    /// What changes the whole image rather than adding to it.
    private var imageMenu: some View {
        Menu {
            Button(L10n.text("image.rotateLeft"), systemImage: "rotate.left") { reorient(.rotateLeft) }
            Button(L10n.text("image.rotateRight"), systemImage: "rotate.right") { reorient(.rotateRight) }
            Button(L10n.text("image.flipHorizontal"), systemImage: "arrow.left.and.right") { reorient(.flipHorizontal) }
            Button(L10n.text("image.flipVertical"), systemImage: "arrow.up.and.down") { reorient(.flipVertical) }

            Divider()

            Button(L10n.text("image.autoCrop"), systemImage: "crop", action: autoCrop)

            Picker(L10n.text("image.resize"), selection: Binding(
                get: { document.outputScale },
                set: { scale in change { $0.outputScale = scale } }
            )) {
                ForEach(AnnotationDocument.outputScales, id: \.self) { scale in
                    Text(L10n.format("annotation.zoomPercent", Int((scale * 100).rounded()))).tag(scale)
                }
            }
        } label: {
            Label(L10n.text("image.title"), systemImage: "photo.on.rectangle.angled")
                .labelStyle(.iconOnly)
                .frame(width: 30, height: 28)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(document.orientation.isIdentity && document.outputScale == 1 ? .clear : accent.opacity(0.18))
        )
        .help("\(L10n.text("image.title"))\n\(L10n.text("image.usage"))")
    }

    private func reorient(_ change: ImageOrientationChange) {
        let size = shown.image.size
        self.change { $0 = $0.reoriented(change, imageSize: size) }
    }

    /// Crops to what is inside a plain border, as ShareX's Auto Crop does.
    private func autoCrop() {
        guard let bounds = shown.reader?.contentBounds() else {
            return
        }
        change { $0.crop = bounds }
    }

    /// Effects frame the whole image, so they sit apart from the tools and
    /// apply whatever is selected.
    private var effectsMenu: some View {
        Menu {
            Section(L10n.text("effects.border")) {
                Button(L10n.text("effects.noBorder")) {
                    change { $0.effects.borderColor = nil }
                }
                ForEach(AnnotationColor.palette, id: \.self) { color in
                    Button {
                        change { $0.effects.borderColor = color }
                    } label: {
                        Label { Text(color.name) } icon: { Image(nsImage: AnnotationStyleBar.swatchImage(color)) }
                    }
                }
                Picker(L10n.text("effects.borderWidth"), selection: Binding(
                    get: { document.effects.borderWidth },
                    set: { width in change { $0.effects.borderWidth = width } }
                )) {
                    ForEach(ImageEffects.borderWidths, id: \.self) { width in
                        Text(L10n.format("effects.points", Int(width))).tag(width)
                    }
                }
                .disabled(document.effects.borderColor == nil)
            }

            Section(L10n.text("effects.margin")) {
                Picker(L10n.text("effects.margin"), selection: Binding(
                    get: { document.effects.margin },
                    set: { margin in change { $0.effects.margin = margin } }
                )) {
                    ForEach(ImageEffects.margins, id: \.self) { margin in
                        Text(margin == 0 ? L10n.text("effects.noMargin") : L10n.format("effects.points", Int(margin)))
                            .tag(margin)
                    }
                }
                Picker(L10n.text("effects.marginColor"), selection: Binding(
                    get: { document.effects.marginColor },
                    set: { color in change { $0.effects.marginColor = color } }
                )) {
                    Text(AnnotationColor.white.name).tag(AnnotationColor?.some(.white))
                    Text(AnnotationColor.black.name).tag(AnnotationColor?.some(.black))
                    Text(L10n.text("effects.transparent")).tag(AnnotationColor?.none)
                }
                .disabled(document.effects.margin == 0)
            }

            Picker(L10n.text("effects.cornerRadius"), selection: Binding(
                get: { document.effects.cornerRadius },
                set: { radius in change { $0.effects.cornerRadius = radius } }
            )) {
                ForEach(ImageEffects.cornerRadii, id: \.self) { radius in
                    Text(radius == 0 ? L10n.text("effects.squareCorners") : L10n.format("effects.points", Int(radius)))
                        .tag(radius)
                }
            }

            Toggle(L10n.text("effects.shadow"), isOn: Binding(
                get: { document.effects.hasShadow },
                set: { isOn in change { $0.effects.hasShadow = isOn } }
            ))

            Section(L10n.text("effects.colorFilter")) {
                Picker(L10n.text("effects.colorFilter"), selection: Binding(
                    get: { document.effects.colorFilter },
                    set: { filter in change { $0.effects.colorFilter = filter } }
                )) {
                    ForEach(ImageColorFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        } label: {
            Label(L10n.text("effects.title"), systemImage: "photo.artframe")
                .labelStyle(.iconOnly)
                .frame(width: 30, height: 28)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(document.effects.isEmpty ? .clear : accent.opacity(0.18))
        )
        .help("\(L10n.text("effects.title"))\n\(L10n.text("effects.usage"))")
    }

    private func iconButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.borderless)
    }

    private var zoomControls: some View {
        HStack(spacing: 2) {
            Button {
                adjustZoom(by: -AnnotationZoom.step)
            } label: {
                Image(systemName: "minus")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(zoomScale <= AnnotationZoom.minimum)
            .keyboardShortcut("-", modifiers: [.command])
            .help("\(L10n.text("annotation.zoomOut"))  ⌘−")

            // Against the image's own size, as other editors show it, not
            // against the fitted size the zoom buttons step from.
            Text(L10n.format("annotation.zoomPercent", Int((displayScale * 100).rounded())))
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(minWidth: 48)

            Button {
                adjustZoom(by: AnnotationZoom.step)
            } label: {
                Image(systemName: "plus")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .disabled(zoomScale >= AnnotationZoom.maximum)
            .keyboardShortcut("+", modifiers: [.command])
            .help("\(L10n.text("annotation.zoomIn"))  ⌘+")

            Button {
                zoomScale = 1
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("0", modifiers: [.command])
            .help("\(L10n.text("annotation.zoomFit"))  ⌘0")
        }
        .padding(3)
        .background(
            Color.primary.opacity(0.055),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        }
    }

    private func adjustZoom(by amount: CGFloat) {
        zoomScale = AnnotationZoom.clamped(zoomScale + amount)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            colorReadout

            Text(outputSizeDescription)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .help(L10n.text("annotation.outputSizeHelp"))

            Text(
                L10n.format(
                    document.annotations.count == 1 ? "annotation.count.one" : "annotation.count.many",
                    document.annotations.count
                )
            )
                .font(.caption)
                .foregroundStyle(.secondary)

            if isAutoBlurring {
                HStack(spacing: 5) {
                    ProgressView()
                        .controlSize(.small)
                    Text(L10n.text("annotation.autoBlur.scanning"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button(L10n.text("annotation.copyText")) {
                onCopyText(flattenedImage())
            }
            .help(L10n.text("annotation.copyTextHelp"))

            Button(L10n.text("app.copy")) {
                onCopy(flattenedImage())
            }
            .keyboardShortcut("c", modifiers: [.command])
            // ⌘C belongs to the selected text while typing, and in Live Text.
            .disabled(isEditingText || selectedTool == .liveText)

            Button(L10n.text("app.saveAs")) {
                onSaveAs(flattenedImage(), document)
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])

            Button(L10n.text("app.save")) {
                onSave(flattenedImage(), document)
            }
            .keyboardShortcut("s", modifiers: [.command])
            .help(replacingFileName.map { L10n.format("annotation.saveReplacesHelp", $0) } ?? "")
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// The eyedropper, then the colour under the pointer as a swatch and its
    /// hex code, which ⇧⌘C copies.
    private var colorReadout: some View {
        HStack(spacing: 6) {
            Toggle(isOn: $isPickingColor) {
                Image(systemName: "eyedropper")
            }
            .toggleStyle(.button)
            .buttonStyle(.borderless)
            .help(L10n.text("annotation.eyedropperHelp"))

            RoundedRectangle(cornerRadius: 3)
                .fill(hoverColor.map { Color(cgColor: $0.cgColor) } ?? .clear)
                .frame(width: 14, height: 14)
                .overlay {
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(Color.primary.opacity(0.25), lineWidth: 1)
                }

            Button(hoverColor.map(colorFormat.code(for:)) ?? "—") {
                if let hoverColor {
                    onCopyColor(hoverColor, colorFormat)
                }
            }
            .buttonStyle(.plain)
            .font(.caption.monospaced())
            .foregroundStyle(hoverColor == nil ? .tertiary : .secondary)
            .lineLimit(1)
            // Tab, as in Shottr. Off while typing, where Tab belongs to the
            // text field.
            .keyboardShortcut(.tab, modifiers: [])
            .disabled(hoverColor == nil || isEditingText)
            .help(L10n.text("annotation.copyColorHelp"))

            Menu {
                Picker(L10n.text("annotation.colorFormat"), selection: Binding(
                    get: { colorFormat },
                    set: { format in
                        colorFormat = format
                        onColorFormatChange(format)
                    }
                )) {
                    ForEach(ColorCodeFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: "chevron.up.chevron.down")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L10n.text("annotation.colorFormat"))
        }
    }

    /// What Save writes: the crop's size in points, and in pixels too when
    /// the capture has more than one per point.
    private var outputSizeDescription: String {
        let crop = document.crop
        let scale = document.outputScale
        let size = shown.image.size
        let width = Int((size.width * crop.width * scale).rounded())
        let height = Int((size.height * crop.height * scale).rounded())
        guard let pixels = shown.reader?.image, CGFloat(pixels.width) > size.width + 0.5 else {
            return L10n.format("annotation.sizePoints", width, height)
        }
        return L10n.format(
            "annotation.sizePointsAndPixels",
            width,
            height,
            Int((CGFloat(pixels.width) * crop.width * scale).rounded()),
            Int((CGFloat(pixels.height) * crop.height * scale).rounded())
        )
    }

    private func flattenedImage() -> NSImage {
        AnnotationRenderer.flatten(image, document: document)
    }
}

#if DEBUG
#Preview("Annotation editor") {
    AnnotationEditorView(
        image: PreviewFixtures.sampleImage(),
        previewImage: PreviewFixtures.sampleImage(),
        initialStyle: .standard,
        onStyleChange: { _ in },
        onSave: { _, _ in },
        onSaveAs: { _, _ in },
        onCopy: { _ in },
        onCopyText: { _ in },
        onCopyColor: { _, _ in }
    )
}
#endif

/// The original turned as the document says, with its preview and the
/// reader the colour readout samples, all made once per orientation.
private struct ShownImage {
    let image: NSImage
    let preview: NSImage
    let reader: PixelReader?

    init(original: NSImage, preview: NSImage, orientation: ImageOrientation) {
        image = orientation.applied(to: original)
        self.preview = orientation.applied(to: preview)
        reader = PixelReader(image)
    }
}

