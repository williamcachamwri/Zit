import SwiftUI
import UIKit

/// Crash-free, high-performance UIKit diff & syntax-highlighted source viewer:
/// - CRITICAL FIX: `UICollectionView.CellRegistration` is eagerly created in `viewDidLoad()` BEFORE
///   `UICollectionViewDiffableDataSource` — NEVER lazily initialized inside `cellProvider` (which
///   throws `NSInternalInconsistencyException` on iOS 18–26 during cell dequeue).
/// - Full Primer PrettyLights syntax highlighting via `SyntaxHighlighter.highlightUIKitLine`.
final class DiffLineCollectionCell: UICollectionViewCell {
    private let gutterLabel = UILabel()
    private let gutterDivider = UIView()
    private let markerLabel = UILabel()
    private let codeLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupHierarchy()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Programmatic cell only")
    }

    private func setupHierarchy() {
        gutterLabel.translatesAutoresizingMaskIntoConstraints = false
        gutterDivider.translatesAutoresizingMaskIntoConstraints = false
        markerLabel.translatesAutoresizingMaskIntoConstraints = false
        codeLabel.translatesAutoresizingMaskIntoConstraints = false

        gutterLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        gutterLabel.textAlignment = .right
        gutterLabel.textColor = .secondaryLabel

        gutterDivider.backgroundColor = UIColor.separator.withAlphaComponent(0.35)

        markerLabel.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
        markerLabel.textAlignment = .center

        codeLabel.font = UIFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        codeLabel.numberOfLines = 0
        codeLabel.lineBreakMode = .byCharWrapping

        contentView.addSubview(gutterLabel)
        contentView.addSubview(gutterDivider)
        contentView.addSubview(markerLabel)
        contentView.addSubview(codeLabel)

        let gutterWidth = gutterLabel.widthAnchor.constraint(equalToConstant: 46)
        gutterWidth.identifier = "DiffCell.gutterWidth"

        NSLayoutConstraint.activate([
            gutterLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 6),
            gutterLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            gutterWidth,

            gutterDivider.leadingAnchor.constraint(equalTo: gutterLabel.trailingAnchor, constant: 6),
            gutterDivider.topAnchor.constraint(equalTo: contentView.topAnchor),
            gutterDivider.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            gutterDivider.widthAnchor.constraint(equalToConstant: 0.6),

            markerLabel.leadingAnchor.constraint(equalTo: gutterDivider.trailingAnchor, constant: 4),
            markerLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            markerLabel.widthAnchor.constraint(equalToConstant: 14),

            codeLabel.leadingAnchor.constraint(equalTo: markerLabel.trailingAnchor, constant: 4),
            codeLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
            codeLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            codeLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -3),
        ])
    }

    func configure(with line: DiffLineItem, language: String?, wrapLines: Bool) {
        codeLabel.numberOfLines = wrapLines ? 0 : 1
        codeLabel.lineBreakMode = wrapLines ? .byCharWrapping : .byClipping

        switch line.kind {
        case .hunkHeader:
            gutterLabel.text = "···"
            markerLabel.text = ""
            let attr = NSAttributedString(
                string: line.content,
                attributes: [
                    .font: UIFont.monospacedSystemFont(ofSize: 12, weight: .medium),
                    .foregroundColor: UIColor(red: 0.35, green: 0.65, blue: 1.0, alpha: 1.0),
                ]
            )
            codeLabel.attributedText = attr
            contentView.backgroundColor = UIColor(red: 0.12, green: 0.43, blue: 0.92, alpha: 0.16)
        case .addition:
            gutterLabel.text = line.newLineNumber.map(String.init) ?? ""
            markerLabel.text = "+"
            markerLabel.textColor = UIColor(red: 0.25, green: 0.78, blue: 0.36, alpha: 1.0)
            codeLabel.attributedText = SyntaxHighlighter.highlightUIKitLine(line.content, language: language)
            contentView.backgroundColor = UIColor(red: 0.18, green: 0.64, blue: 0.27, alpha: 0.18)
        case .deletion:
            gutterLabel.text = line.oldLineNumber.map(String.init) ?? ""
            markerLabel.text = "-"
            markerLabel.textColor = UIColor(red: 0.97, green: 0.32, blue: 0.29, alpha: 1.0)
            codeLabel.attributedText = SyntaxHighlighter.highlightUIKitLine(line.content, language: language)
            contentView.backgroundColor = UIColor(red: 0.85, green: 0.21, blue: 0.20, alpha: 0.18)
        case .context:
            let oldStr = line.oldLineNumber.map(String.init) ?? ""
            let newStr = line.newLineNumber.map(String.init) ?? ""
            gutterLabel.text = oldStr == newStr ? newStr : "\(oldStr) \(newStr)"
            markerLabel.text = ""
            codeLabel.attributedText = SyntaxHighlighter.highlightUIKitLine(line.content, language: language)
            contentView.backgroundColor = .clear
        }
    }
}

final class NativeDiffViewController: UIViewController {
    nonisolated private enum Section: Int, Hashable, Sendable {
        case main = 0
    }

    private var linesByID: [String: DiffLineItem] = [:]
    private var orderedIDs: [String] = []
    private var language: String?
    private var wrapLines: Bool = true
    private var collectionView: UICollectionView?
    private var dataSource: UICollectionViewDiffableDataSource<Section, String>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(22))
        let item = NSCollectionLayoutItem(layoutSize: itemSize)
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: itemSize, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        let layout = UICollectionViewCompositionalLayout(section: section)

        let cv = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        cv.translatesAutoresizingMaskIntoConstraints = false
        cv.backgroundColor = .clear
        cv.allowsSelection = false
        cv.alwaysBounceVertical = true
        view.addSubview(cv)
        self.collectionView = cv

        NSLayoutConstraint.activate([
            cv.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            cv.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            cv.topAnchor.constraint(equalTo: view.topAnchor),
            cv.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        // Eagerly register cell BEFORE constructing DiffableDataSource!
        let registration = UICollectionView.CellRegistration<DiffLineCollectionCell, DiffLineItem> { [weak self] cell, _, item in
            cell.configure(with: item, language: self?.language, wrapLines: self?.wrapLines ?? true)
        }

        let ds = UICollectionViewDiffableDataSource<Section, String>(collectionView: cv) { [weak self] collectionView, indexPath, lineID in
            guard let self, let item = self.linesByID[lineID] else { return nil }
            return collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: item)
        }
        self.dataSource = ds

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.reconfigureVisible()
        }

        applySnapshot(initial: true)
    }

    func update(lines: [DiffLineItem], language: String?, wrapLines: Bool) {
        var nextMap: [String: DiffLineItem] = [:]
        nextMap.reserveCapacity(lines.count)
        var nextIDs: [String] = []
        nextIDs.reserveCapacity(lines.count)
        for line in lines where nextMap[line.id] == nil {
            nextMap[line.id] = line
            nextIDs.append(line.id)
        }

        let styleChanged = (self.language != language) || (self.wrapLines != wrapLines)
        guard nextIDs != orderedIDs || styleChanged else { return }

        self.linesByID = nextMap
        self.orderedIDs = nextIDs
        self.language = language
        self.wrapLines = wrapLines

        if isViewLoaded {
            if styleChanged && nextIDs == orderedIDs {
                reconfigureVisible()
            } else {
                applySnapshot(initial: false)
            }
        }
    }

    private func applySnapshot(initial: Bool) {
        guard let dataSource else { return }
        var snapshot = NSDiffableDataSourceSnapshot<Section, String>()
        snapshot.appendSections([.main])
        snapshot.appendItems(orderedIDs, toSection: .main)
        if initial {
            dataSource.applySnapshotUsingReloadData(snapshot)
        } else {
            dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    private func reconfigureVisible() {
        guard let dataSource else { return }
        var snapshot = dataSource.snapshot()
        guard !snapshot.itemIdentifiers.isEmpty else { return }
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: false)
    }
}

struct NativeDiffCollectionRepresentable: UIViewControllerRepresentable {
    let lines: [DiffLineItem]
    var language: String? = nil
    var wrapLines: Bool = true

    func makeUIViewController(context: Context) -> NativeDiffViewController {
        let vc = NativeDiffViewController()
        vc.update(lines: lines, language: language, wrapLines: wrapLines)
        return vc
    }

    func updateUIViewController(_ uiViewController: NativeDiffViewController, context: Context) {
        uiViewController.update(lines: lines, language: language, wrapLines: wrapLines)
    }
}
