#if canImport(UIKit)
import UIKit

/// The emoji panel, laid out like the iOS 26 emoji keyboard. All figures
/// are measured from the owner's iPhone 15 Pro screenshots at 393 pt
/// (2026-11-03, `docs/EMOJI.md`):
///
/// - search field: y 10, 40 tall, full width (we have no Genmoji button)
/// - grid: 4 rows filled column by column, 54.2 pt square cells, one
///   continuous horizontal scroll with a gap column between sections
/// - category bar: centre 24.2 pt above the bottom, letters key on the left,
///   delete on the right
///
/// Two ways to move between sections, as on iOS: swipe the grid, or drag
/// along the category bar, which turns into one capsule while the finger
/// scrubs through the whole list. Both tick once as a new section starts.
public final class EmojiPanelView: UIView, UICollectionViewDataSource, UICollectionViewDelegate {

    public var onEmoji: ((String) -> Void)?
    public var onDelete: (() -> Void)?
    /// The letters key (АБВ / ABC): back to the keyboard.
    public var onDismiss: (() -> Void)?
    /// The search field was tapped.
    public var onSearch: (() -> Void)?
    /// The ✕ in the search field.
    public var onClearSearch: (() -> Void)?
    /// The keyboard button at the search field's right end: back to the
    /// letters. A custom keyboard can't see the user tap the text field
    /// (owner, build 148), so this is the way out of search to the regular
    /// layout. Styled like the system's Genmoji button, as a circle with
    /// only an icon (owner, build 149).
    public var onBack: (() -> Void)?

    /// Put `keyboard` and this panel (siblings) in their search-mode or
    /// panel-mode arrangement. Shared by the extension and the Lab.
    ///
    /// In search the keys come in front of the panel, so a top-row key's
    /// callout draws over the results row instead of under it, and they may
    /// rise into it. The keys' bounds start below the panel's controls, so
    /// touches up there still reach the panel.
    public static func arrange(keyboard: KeyboardView, under panel: EmojiPanelView, searching: Bool) {
        keyboard.hidesSuggestionBar = searching
        keyboard.returnKeyIsDone = searching
        keyboard.calloutHeadroom = searching ? searchKeysTop : 0
        keyboard.superview?.bringSubviewToFront(searching ? keyboard : panel)
    }

    // MARK: Search mode

    /// Where the keyboard's keys start in search mode: field and results
    /// above, the letter rows below (measured: keys from y 112 of 317).
    public static let searchKeysTop: CGFloat = 112

    public private(set) var isSearching = false
    private let queryLabel = UILabel()
    private let caret = UIView()
    private let clearButton = UIButton(type: .custom)
    private let backButton = UIButton(type: .custom)
    private let resultsStrip = ResultsStrip()
    private var resultButtons: [UIButton] = []
    private var results: [String] = []

    public func beginSearch() {
        isSearching = true
        applySearchState()
    }

    public func endSearch() {
        isSearching = false
        applySearchState()
    }

    /// The query as typed, and what to show for it (recents when nothing
    /// matches — the caller decides).
    public func showSearch(query: String, results: [String]) {
        queryLabel.text = query
        searchPlaceholder.isHidden = !query.isEmpty
        clearButton.isHidden = query.isEmpty
        if results != self.results {
            self.results = results
            rebuildResults()
        }
        setNeedsLayout()
    }

    private func applySearchState() {
        collectionView.isHidden = isSearching
        categoryBar.isHidden = isSearching
        lettersButton.isHidden = isSearching
        deleteButton.isHidden = isSearching
        resultsStrip.isHidden = !isSearching
        backButton.isHidden = !isSearching
        queryLabel.isHidden = !isSearching
        caret.isHidden = !isSearching
        clearButton.isHidden = !isSearching || (queryLabel.text ?? "").isEmpty
        searchPlaceholder.isHidden = isSearching && !(queryLabel.text ?? "").isEmpty
        // While searching the field is a container (query + ✕ for VoiceOver),
        // not one "tap to search" button.
        searchField.isAccessibilityElement = !isSearching
        queryLabel.isAccessibilityElement = isSearching
        if isSearching {
            let blink = CABasicAnimation(keyPath: "opacity")
            blink.fromValue = 1
            blink.toValue = 0
            blink.duration = 0.5
            blink.autoreverses = true
            blink.repeatCount = .infinity
            blink.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            caret.layer.add(blink, forKey: "blink")
        } else {
            caret.layer.removeAllAnimations()
            queryLabel.text = ""
            results = []
            rebuildResults()
        }
        setNeedsLayout()
    }

    private func rebuildResults() {
        resultButtons.forEach { $0.removeFromSuperview() }
        resultButtons = results.enumerated().map { index, emoji in
            let button = UIButton(type: .custom)
            button.setTitle(emoji, for: .normal)
            // The grid's glyph size (owner, build 153: results looked bigger).
            button.titleLabel?.font = EmojiCell.font(forPitch: cellPitch)
            button.tag = index
            button.accessibilityLabel = emoji
            button.accessibilityTraits = .keyboardKey
            button.addTarget(self, action: #selector(resultTapped(_:)), for: .touchUpInside)
            resultsStrip.addSubview(button)
            return button
        }
        resultsStrip.contentOffset = CGPoint(x: -resultsStrip.contentInset.left, y: 0)
    }

    /// Feedback on the tap's lift only, like the grid: a scroll of the
    /// strip starts on some emoji and must not buzz (owner, build 153).
    @objc private func resultTapped(_ sender: UIButton) {
        guard sender.tag < results.count else { return }
        buttonPressed()
        onEmoji?(results[sender.tag])
    }

    @objc private func backTapped() {
        onBack?()
    }

    @objc private func clearTapped() {
        onClearSearch?()
    }

    /// Key-press feedback on the press of the panel's buttons (АБВ, ✕),
    /// like a key (owner, build 145).
    @objc private func buttonPressed() {
        if playsHaptics { haptics.impactOccurred(intensity: 0.8) }
        if playsSounds { UIDevice.current.playInputClick() }
        haptics.prepare()
    }

    /// In search mode the keys below belong to the keyboard view underneath.
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if isSearching, point.y >= Self.searchKeysTop { return nil }
        return super.hitTest(point, with: event)
    }

    /// Hidden means gone for VoiceOver and UI tests too: its АБВ and delete
    /// must not shadow the keyboard's own while the letters are up.
    public override var isHidden: Bool {
        didSet { accessibilityElementsHidden = isHidden }
    }

    public var playsHaptics = true
    public var playsSounds = true
    public var lettersTitle = "АБВ" {
        didSet { lettersButton.setTitle(lettersTitle, for: .normal) }
    }

    public var appearance: UIKeyboardAppearance = .dark {
        didSet { if appearance != oldValue { applyAppearance() } }
    }

    /// The keyboard view's veil (see `KeyboardView.usesHostMaterial`).
    public var usesHostMaterial = false {
        didSet { applyAppearance() }
    }

    // MARK: Model

    private struct Section {
        let category: EmojiCatalog.Category
        let emoji: [String]
    }

    private var sections: [Section] = []

    /// Show `catalog`'s sections after `recents`. The recents are a snapshot:
    /// like iOS, the list doesn't reshuffle while the panel is open.
    public func reload(catalog: EmojiCatalog, recents: [String]) {
        sections = [Section(category: .recents, emoji: recents)]
            + catalog.sections.map { Section(category: $0.category, emoji: $0.emoji) }
        collectionView.reloadData()
        collectionView.layoutIfNeeded()
        scroll(toSection: recents.isEmpty ? 1 : 0)
        updateHighlight()
    }

    // MARK: Views

    /// The panel's fill. A view rather than the background colour so search
    /// mode can paint only the top, leaving the keys below visible.
    private let backdrop = UIView()
    private let searchField = UIControl()
    private let searchIcon = UIImageView()
    private let searchPlaceholder = UILabel()
    private let layout = UICollectionViewFlowLayout()
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private let lettersButton = UIButton(type: .custom)
    private let deleteButton = UIButton(type: .custom)
    private let categoryBar = UIView()
    private var categoryIcons: [UIImageView] = []
    /// The current section's circle; while scrubbing, a capsule over the bar.
    private let highlight = UIView()
    private let haptics = UIImpactFeedbackGenerator(style: .light)

    /// Line icons for the category bar, in section order. SF Symbols standing
    /// in for the system's private glyphs.
    private static let iconNames: [EmojiCatalog.Category: String] = [
        .recents: "clock",
        .people: "face.smiling",
        .nature: "pawprint",
        .food: "carrot",
        .activity: "soccerball",
        .travel: "car",
        .objects: "lightbulb",
        .symbols: "heart",
        .flags: "flag",
    ]

    public static let searchPlaceholderText = "Эможи хайх"

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = false
        backdrop.isUserInteractionEnabled = false
        addSubview(backdrop)

        searchField.layer.cornerCurve = .continuous
        searchField.addTarget(self, action: #selector(searchTapped), for: .touchUpInside)
        searchField.accessibilityLabel = Self.searchPlaceholderText
        searchField.isAccessibilityElement = true
        searchField.accessibilityTraits = .searchField
        searchIcon.image = UIImage(
            systemName: "magnifyingglass",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        )
        searchIcon.contentMode = .center
        searchPlaceholder.text = Self.searchPlaceholderText
        searchPlaceholder.font = .systemFont(ofSize: 17)
        searchField.addSubview(searchIcon)
        searchField.addSubview(searchPlaceholder)
        searchIcon.isUserInteractionEnabled = false
        searchPlaceholder.isUserInteractionEnabled = false
        queryLabel.font = .systemFont(ofSize: 17)
        queryLabel.isUserInteractionEnabled = false
        searchField.addSubview(queryLabel)
        caret.isUserInteractionEnabled = false
        caret.backgroundColor = UIColor(red: 0, green: 122 / 255, blue: 1, alpha: 1)
        caret.layer.cornerRadius = 1
        searchField.addSubview(caret)
        clearButton.setImage(UIImage(
            systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        ), for: .normal)
        clearButton.accessibilityLabel = "clear search"
        clearButton.addTarget(self, action: #selector(buttonPressed), for: .touchDown)
        clearButton.addTarget(self, action: #selector(clearTapped), for: .touchUpInside)
        searchField.addSubview(clearButton)
        addSubview(searchField)
        backButton.setImage(UIImage(
            systemName: "keyboard",
            // The search row's icon style, as the magnifier: 17 pt medium.
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        ), for: .normal)
        backButton.layer.cornerCurve = .continuous
        backButton.accessibilityLabel = "keyboard"
        backButton.addTarget(self, action: #selector(buttonPressed), for: .touchDown)
        backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        addSubview(backButton)
        resultsStrip.showsHorizontalScrollIndicator = false
        resultsStrip.alwaysBounceHorizontal = true
        resultsStrip.delaysContentTouches = false
        resultsStrip.accessibilityIdentifier = "emoji-results"
        addSubview(resultsStrip)

        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.decelerationRate = .normal
        collectionView.delaysContentTouches = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(EmojiCell.self, forCellWithReuseIdentifier: EmojiCell.reuseID)
        collectionView.accessibilityIdentifier = "emoji-grid"
        addSubview(collectionView)

        addSubview(categoryBar)
        highlight.isUserInteractionEnabled = false
        categoryBar.addSubview(highlight)
        for category in EmojiCatalog.Category.allCases {
            let icon = UIImageView(image: UIImage(
                systemName: Self.iconNames[category] ?? "circle",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .regular)
            ))
            icon.contentMode = .center
            icon.isAccessibilityElement = true
            icon.accessibilityLabel = category.rawValue
            icon.accessibilityTraits = .button
            categoryBar.addSubview(icon)
            categoryIcons.append(icon)
        }

        lettersButton.setTitle(lettersTitle, for: .normal)
        lettersButton.titleLabel?.font = .systemFont(ofSize: 16)
        lettersButton.contentHorizontalAlignment = .left
        lettersButton.addTarget(self, action: #selector(buttonPressed), for: .touchDown)
        lettersButton.addTarget(self, action: #selector(lettersTapped), for: .touchUpInside)
        lettersButton.accessibilityLabel = "АБВ"
        addSubview(lettersButton)

        deleteButton.setImage(UIImage(
            systemName: "delete.left",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        ), for: .normal)
        deleteButton.accessibilityLabel = "delete"
        deleteButton.addTarget(self, action: #selector(deleteDown), for: .touchDown)
        deleteButton.addTarget(self, action: #selector(deleteUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        addSubview(deleteButton)

        applyAppearance()
        applySearchState()
        haptics.prepare()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Appearance

    private var dark: Bool { appearance == .dark }

    private func applyAppearance() {
        // Measured: panel 33 / 224; search field and selected circle 59 / 237
        // in dark, field 237 and circle 205 in light.
        let panel = dark
            ? UIColor(red: 29 / 255, green: 29 / 255, blue: 29 / 255, alpha: 1)
            : UIColor(red: 226 / 255, green: 228 / 255, blue: 231 / 255, alpha: 1)
        backgroundColor = .clear
        backdrop.backgroundColor = usesHostMaterial ? panel.withAlphaComponent(0.011) : panel
        searchField.backgroundColor = dark
            ? UIColor(white: 1, alpha: 0.12)
            : UIColor(white: 1, alpha: 0.45)
        let ink: UIColor = dark ? .white : .black
        searchIcon.tintColor = ink.withAlphaComponent(0.5)
        searchPlaceholder.textColor = ink.withAlphaComponent(0.5)
        queryLabel.textColor = ink
        clearButton.tintColor = ink.withAlphaComponent(0.4)
        backButton.tintColor = ink.withAlphaComponent(0.5) // the magnifier's grey (owner, build 151)
        backButton.backgroundColor = searchField.backgroundColor // the field's own fill
        lettersButton.setTitleColor(ink, for: .normal)
        deleteButton.tintColor = ink
        for icon in categoryIcons { icon.tintColor = ink.withAlphaComponent(dark ? 0.9 : 0.75) }
        highlight.backgroundColor = dark
            ? UIColor(white: 1, alpha: 0.13)
            : UIColor(white: 0, alpha: 0.09)
        overrideUserInterfaceStyle = dark ? .dark : .light
    }

    // MARK: Layout

    /// Measured at the 317 pt panel; other heights scale the grid only.
    private static let searchTop: CGFloat = 10
    private static let searchHeight: CGFloat = 40
    private static let gridTopGap: CGFloat = 8.2
    private static let barCenterFromBottom: CGFloat = 24.2
    private static let gridBottomGap: CGFloat = 17.7
    private static let sideInset: CGFloat = 7.1
    /// How far past the line between two icons the scrubbing finger must go
    /// before the section changes.
    private static let scrubHysteresis: CGFloat = 4
    /// Extra space after each section, the gap column on iOS.
    private static let sectionGap: CGFloat = 23

    private var cellPitch: CGFloat = 54.2

    public override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        backdrop.frame = isSearching
            ? CGRect(x: 0, y: 0, width: width, height: Self.searchKeysTop)
            : bounds
        // Same height in both modes (owner, 2026-11-03), though iOS drops it
        // 7 pt when searching. In search the keyboard button sits at the
        // right end where the system's Genmoji button is: 9.3 pt from the
        // field and from the edge (measured), a 40 pt circle.
        let margin: CGFloat = 9.3
        let circle = Self.searchHeight
        backButton.frame = CGRect(
            x: width - margin - circle, y: Self.searchTop, width: circle, height: circle
        )
        backButton.layer.cornerRadius = circle / 2
        let fieldRight = isSearching ? backButton.frame.minX - margin : width - margin
        searchField.frame = CGRect(
            x: margin, y: Self.searchTop, width: fieldRight - margin, height: Self.searchHeight
        )
        let fieldWidth = searchField.bounds.width
        clearButton.frame = CGRect(x: fieldWidth - 40, y: 0, width: 40, height: Self.searchHeight)
        let textWidth = min(
            queryLabel.sizeThatFits(CGSize(width: .greatestFiniteMagnitude, height: Self.searchHeight)).width,
            fieldWidth - 40 - 44
        )
        queryLabel.frame = CGRect(x: 40, y: 0, width: textWidth, height: Self.searchHeight)
        caret.frame = CGRect(x: 40 + textWidth + 1, y: 10, width: 2, height: Self.searchHeight - 20)
        // Results: centre y 82.7, spaced like the grid's columns (owner,
        // build 153), so a result looks exactly like the same emoji there.
        let stripPitch = cellPitch
        resultsStrip.frame = CGRect(x: 0, y: 82.7 - stripPitch / 2, width: width, height: stripPitch)
        resultsStrip.contentInset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        for (index, button) in resultButtons.enumerated() {
            button.frame = CGRect(x: CGFloat(index) * stripPitch, y: 0, width: stripPitch, height: stripPitch)
        }
        resultsStrip.contentSize = CGSize(width: CGFloat(resultButtons.count) * stripPitch, height: stripPitch)
        searchField.layer.cornerRadius = Self.searchHeight / 2
        searchIcon.frame = CGRect(x: 10, y: 0, width: 24, height: Self.searchHeight)
        searchPlaceholder.frame = CGRect(
            x: 40, y: 0, width: searchField.bounds.width - 52, height: Self.searchHeight
        )

        let gridTop = Self.searchTop + Self.searchHeight + Self.gridTopGap
        let barCenter = bounds.height - Self.barCenterFromBottom
        let gridBottom = barCenter - Self.gridBottomGap
        let pitch = max((gridBottom - gridTop) / 4, 20)
        if pitch != cellPitch || layout.itemSize.width != pitch {
            cellPitch = pitch
            layout.itemSize = CGSize(width: pitch, height: pitch)
            layout.sectionInset = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: Self.sectionGap)
            layout.invalidateLayout()
            // Cells already on screen carry the old glyph size.
            collectionView.reloadData()
        }
        collectionView.frame = CGRect(x: 0, y: gridTop, width: width, height: pitch * 4)
        collectionView.contentInset = UIEdgeInsets(top: 0, left: Self.sideInset, bottom: 0, right: Self.sideInset)

        // Category bar: letters key at the left margin, delete at the right,
        // the nine icons spread between them.
        let barHeight: CGFloat = 40
        lettersButton.frame = CGRect(x: 13, y: barCenter - barHeight / 2, width: 40, height: barHeight)
        deleteButton.frame = CGRect(x: width - 52, y: barCenter - barHeight / 2, width: 48, height: barHeight)
        let left = lettersButton.frame.maxX + 2
        let right = deleteButton.frame.minX - 2
        categoryBar.frame = CGRect(x: left, y: barCenter - barHeight / 2, width: right - left, height: barHeight)
        let iconPitch = min(categoryBar.bounds.width / CGFloat(categoryIcons.count), 34)
        let groupWidth = iconPitch * CGFloat(categoryIcons.count)
        let start = (categoryBar.bounds.width - groupWidth) / 2
        for (index, icon) in categoryIcons.enumerated() {
            icon.frame = CGRect(
                x: start + CGFloat(index) * iconPitch, y: 0, width: iconPitch, height: barHeight
            )
        }
        updateHighlight()
    }

    // MARK: Data source

    public func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

    public func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].emoji.count
    }

    public func collectionView(
        _ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: EmojiCell.reuseID, for: indexPath
        ) as! EmojiCell // swiftlint:disable:this force_cast
        cell.configure(sections[indexPath.section].emoji[indexPath.item], pitch: cellPitch, dark: dark)
        return cell
    }

    /// Feedback on the tap's lift, never on touch-down: every swipe of the
    /// grid starts on some emoji, and must not buzz (owner, build 143).
    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if playsHaptics { haptics.impactOccurred(intensity: 0.8) }
        if playsSounds { UIDevice.current.playInputClick() }
        haptics.prepare()
        collectionView.deselectItem(at: indexPath, animated: false)
        onEmoji?(sections[indexPath.section].emoji[indexPath.item])
    }

    // MARK: Sections

    /// Where each section starts, in content x. A section starts on a new
    /// column, so it is its first cell's left edge.
    private func sectionStart(_ section: Int) -> CGFloat? {
        guard section < sections.count, !sections[section].emoji.isEmpty,
              let attributes = layout.layoutAttributesForItem(at: IndexPath(item: 0, section: section))
        else { return nil }
        return attributes.frame.minX
    }

    private var sectionStarts: [CGFloat] {
        (0..<sections.count).map { sectionStart($0) ?? .infinity }
    }

    /// Content x at the grid's left edge.
    private var visibleLeft: CGFloat {
        collectionView.contentOffset.x + collectionView.contentInset.left
    }

    /// The section owning the grid's left edge (plus half a column, so a
    /// section counts as started once its first column is half in view).
    private func currentSection() -> Int {
        let x = visibleLeft + cellPitch / 2
        var current = 0
        for (index, start) in sectionStarts.enumerated() where start <= x {
            current = index
        }
        return current
    }

    private func scroll(toSection section: Int) {
        guard let start = sectionStart(section) else { return }
        let maxOffset = max(collectionView.contentSize.width - collectionView.bounds.width
                            + collectionView.contentInset.right, -collectionView.contentInset.left)
        let x = min(start - collectionView.contentInset.left, maxOffset)
        collectionView.setContentOffset(CGPoint(x: x, y: 0), animated: false)
        lastSection = currentSection()
    }

    private var lastSection = 0

    /// Scrolling the grid only moves the highlight; it never vibrates
    /// (owner, build 143). While scrubbing, the finger owns the section.
    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !scrubbing else { return }
        lastSection = currentSection()
        updateHighlight()
    }

    private func tick() {
        if playsHaptics { haptics.impactOccurred(intensity: 0.7) }
        haptics.prepare()
    }

    private func updateHighlight() {
        guard !categoryIcons.isEmpty, categoryBar.bounds.width > 0 else { return }
        if scrubbing {
            // One capsule over the whole row of icons.
            let first = categoryIcons.first!.frame, last = categoryIcons.last!.frame
            let height: CGFloat = 30
            highlight.frame = CGRect(
                x: first.minX, y: (categoryBar.bounds.height - height) / 2,
                width: last.maxX - first.minX, height: height
            )
            highlight.layer.cornerRadius = height / 2
            return
        }
        let index = min(lastSection, categoryIcons.count - 1)
        let icon = categoryIcons[index].frame
        let size: CGFloat = 30
        highlight.frame = CGRect(x: icon.midX - size / 2, y: icon.midY - size / 2, width: size, height: size)
        highlight.layer.cornerRadius = size / 2
    }

    // MARK: Category bar: tap to jump, drag to scrub

    private var scrubbing = false
    private var barTouchStart: CGPoint?

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let point = touch.location(in: categoryBar)
        guard categoryBar.bounds.insetBy(dx: 0, dy: -6).contains(point) else { return }
        barTouchStart = point
        scrubLastX = point.x
        lastTickedIcon = iconIndex(at: point.x) // the icon under the finger already counts
        collectionView.setContentOffset(collectionView.contentOffset, animated: false) // stop a fling
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let start = barTouchStart, let touch = touches.first else { return }
        let point = touch.location(in: categoryBar)
        if !scrubbing, abs(point.x - start.x) > 8 {
            scrubbing = true
            UIView.animate(withDuration: 0.15) { self.updateHighlight() }
        }
        if scrubbing { scrub(to: point.x) }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let start = barTouchStart else { return }
        barTouchStart = nil
        if scrubbing {
            scrubbing = false
            UIView.animate(withDuration: 0.15) { self.updateHighlight() }
            return
        }
        // A tap jumps to the section's start and ticks (owner, build 145).
        if let index = iconIndex(at: start.x) {
            // Felt on the lift: until then it may still become a scrub.
            buttonPressed()
            scroll(toSection: index)
            updateHighlight()
        }
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        barTouchStart = nil
        if scrubbing {
            scrubbing = false
            updateHighlight()
        }
    }

    private func iconIndex(at x: CGFloat) -> Int? {
        categoryIcons.firstIndex { $0.frame.minX - 4 <= x && x < $0.frame.maxX + 4 }
            ?? (x < (categoryIcons.first?.frame.minX ?? 0) ? 0
                : x >= (categoryIcons.last?.frame.maxX ?? 0) ? categoryIcons.count - 1 : nil)
    }

    /// Finger over icon i at fraction f of its width → that far into section
    /// i, as the system's scrubber does (it lands mid-section, not only on
    /// section starts). Ticks as each new section starts.
    private func scrub(to x: CGFloat) {
        guard let first = categoryIcons.first?.frame, let last = categoryIcons.last?.frame else { return }
        let clamped = min(max(x, first.minX), last.maxX - 0.5)
        let pitch = first.width
        var index = min(Int((clamped - first.minX) / pitch), sections.count - 1)
        // Hysteresis: a finger resting on the line between two icons must
        // not flip between them (each flip was a tick: "feels stuck").
        if index != lastSection, abs(index - lastSection) == 1 {
            let boundary = first.minX + CGFloat(max(index, lastSection)) * pitch
            if abs(clamped - boundary) < Self.scrubHysteresis { index = lastSection }
        }
        let fraction = min(max((clamped - first.minX) / pitch - CGFloat(index), 0), 1)
        let starts = sectionStarts
        guard starts[index].isFinite else { return }
        let end = index + 1 < starts.count && starts[index + 1].isFinite
            ? starts[index + 1]
            : collectionView.contentSize.width
        let target = starts[index] + (end - starts[index]) * fraction
        let maxOffset = max(collectionView.contentSize.width - collectionView.bounds.width
                            + collectionView.contentInset.right, -collectionView.contentInset.left)
        let offset = min(max(target - collectionView.contentInset.left, -collectionView.contentInset.left), maxOffset)
        collectionView.setContentOffset(CGPoint(x: offset, y: 0), animated: false)
        // Near the end the grid can't scroll far enough for the last section
        // to own the left edge; the finger decides the section instead.
        lastSection = index
        tickIfCrossingIconCentre(to: x)
    }

    /// One tick as the finger reaches the middle of an icon, once per icon
    /// (owner, build 144): not at the boundaries between icons, and not
    /// again for the same icon until another one has ticked.
    private func tickIfCrossingIconCentre(to x: CGFloat) {
        defer { scrubLastX = x }
        guard let previous = scrubLastX else { return }
        let low = min(previous, x), high = max(previous, x)
        // Moving right, the rightmost centre crossed is the one reached last.
        let crossed = categoryIcons.indices.filter {
            let mid = categoryIcons[$0].frame.midX
            return low < mid && mid <= high
        }
        guard let reached = x >= previous ? crossed.last : crossed.first,
              reached != lastTickedIcon else { return }
        lastTickedIcon = reached
        tick()
    }

    /// Scrub state for the centre ticks.
    private var scrubLastX: CGFloat?
    private var lastTickedIcon: Int?

    // MARK: Buttons

    @objc private func searchTapped() { onSearch?() }

    @objc private func lettersTapped() {
        onDismiss?()
    }

    private var deleteTimer: Timer?

    @objc private func deleteDown() {
        if playsHaptics { haptics.impactOccurred(intensity: 0.8) }
        if playsSounds { UIDevice.current.playInputClick() }
        onDelete?()
        deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            self?.deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                self?.onDelete?()
            }
        }
    }

    @objc private func deleteUp() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }
}

/// The search results row. Its emoji are buttons, and a plain scroll view
/// never cancels a touch that started on a control, so a drag starting on
/// an emoji would not scroll (owner, build 146). Drags win here; a tap that
/// doesn't move still reaches the button.
final class ResultsStrip: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool { true }
}

/// One emoji in the grid. Pressed, it sits on a rounded square like iOS's.
final class EmojiCell: UICollectionViewCell {
    static let reuseID = "emoji"
    private let label = UILabel()
    private let pressed = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        pressed.layer.cornerRadius = 10
        pressed.layer.cornerCurve = .continuous
        pressed.isHidden = true
        contentView.addSubview(pressed)
        label.textAlignment = .center
        contentView.addSubview(label)
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// ~35 pt of ink in a 54.2 pt cell, as on the system keyboard; Apple
    /// Color Emoji inks ~0.92 of its point size (measured in the sim).
    /// Shared with the search results so both draw the same size.
    static func font(forPitch pitch: CGFloat) -> UIFont {
        .systemFont(ofSize: (pitch * 0.70).rounded())
    }

    func configure(_ emoji: String, pitch: CGFloat, dark: Bool) {
        label.text = emoji
        label.font = Self.font(forPitch: pitch)
        accessibilityLabel = emoji
        pressed.backgroundColor = dark ? UIColor(white: 1, alpha: 0.16) : UIColor(white: 0, alpha: 0.08)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = contentView.bounds
        pressed.frame = contentView.bounds.insetBy(dx: 2, dy: 2)
    }

    override var isHighlighted: Bool {
        didSet { pressed.isHidden = !isHighlighted }
    }
}
#endif
