import SwiftUI
import UIKit

/// High-performance UIKit diff & source viewer following `/uikit-expert` best practices:
/// - `UICollectionViewDiffableDataSource` keyed by stable line IDs
/// - `UICollectionView.CellRegistration` stored once as a property
/// - Batch Auto Layout activation (`NSLayoutConstraint.activate`)
/// - `registerForTraitChanges` for dynamic dark/light re-resolution
final class DiffLineCollectionCell: UICollectionViewCell {
    private let gutterLabel = UILabel()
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
        markerLabel.translatesAutoresizingMaskIntoConstraints = false
        codeLabel.translatesAutoresizingMaskIntoConstraints = false

        gutterLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        gutterLabel.textAlignment = .right
        gutterLabel.textColor = .secondaryLabel

        markerLabel.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
        markerLabel.textAlignment = .center

        codeLabel.font = UIFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        codeLabel.numberOfLines = 0
        codeLabel.adjustsFontForContentSizeCategory = true

        contentView.addSubview(gutterLabel)
        contentView.addSubview(markerLabel)
        contentView.addSubview(codeLabel)

        let gutterWidth = gutterLabel.widthAnchor.constraint(equalToConstant: 56)
        gutterWidth.identifier = "DiffCell.gutterWidth"

        NSLayoutConstraint.activate([
            gutterLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 6),
            gutterLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            gutterWidth,

            markerLabel.leadingAnchor.constraint(equalTo: gutterLabel.trailingAnchor, constant: 6),
            markerLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            markerLabel.widthAnchor.constraint(equalToConstant: 14),

            codeLabel.leadingAnchor.constraint(equalTo: markerLabel.trailingAnchor, constant: 4),
            codeLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
            codeLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            codeLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -3),
        ])
    }

    func configure(with line: DiffLineItem) {
        switch line.kind {
        case .hunkHeader:
            gutterLabel.text = "···"
            markerLabel.text = ""
            codeLabel.text = line.content
            codeLabel.textColor = UIColor(red: 0.35, green: 0.65, blue: 1.0, alpha: 1.0)
            contentView.backgroundColor = UIColor(red: 0.12, green: 0.43, blue: 0.92, alpha: 0.16)
        case .addition:
            gutterLabel.text = line.newLineNumber.map(String.init) ?? ""
            markerLabel.text = "+"
            markerLabel.textColor = UIColor(red: 0.25, green: 0.78, blue: 0.36, alpha: 1.0)
            codeLabel.text = line.content.isEmpty ? " " : line.content
            codeLabel.textColor = .label
            contentView.backgroundColor = UIColor(red: 0.18, green: 0.64, blue: 0.27, alpha: 0.18)
        case .deletion:
            gutterLabel.text = line.oldLineNumber.map(String.init) ?? ""
            markerLabel.text = "-"
            markerLabel.textColor = UIColor(red: 0.97, green: 0.32, blue: 0.29, alpha: 1.0)
            codeLabel.text = line.content.isEmpty ? " " : line.content
            codeLabel.textColor = .label
            contentView.backgroundColor = UIColor(red: 0.85, green: 0.21, blue: 0.20, alpha: 0.18)
        case .context:
            let oldStr = line.oldLineNumber.map(String.init) ?? ""
            let newStr = line.newLineNumber.map(String.init) ?? ""
            gutterLabel.text = oldStr == newStr ? newStr : "\(oldStr) \(newStr)"
            markerLabel.text = " "
            codeLabel.text = line.content.isEmpty ? " " : line.content
            codeLabel.textColor = .secondaryLabel
            contentView.backgroundColor = .clear
        }
    }
}

final class NativeDiffViewController: UIViewController {
    nonisolated private enum Section: Hashable, Sendable {
        case main
    }

    private var linesByID: [String: DiffLineItem] = [:]
    private var orderedIDs: [String] = []
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, String>!

    private lazy var cellRegistration = UICollectionView.CellRegistration<DiffLineCollectionCell, DiffLineItem> { cell, _, item in
        cell.configure(with: item)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(22))
        let item = NSCollectionLayoutItem(layoutSize: itemSize)
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: itemSize, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        let layout = UICollectionViewCompositionalLayout(section: section)

        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .clear
        collectionView.allowsSelection = false
        view.addSubview(collectionView)

        NSLayoutConstraint.activate([
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        dataSource = UICollectionViewDiffableDataSource<Section, String>(collectionView: collectionView) { [weak self] cv, indexPath, lineID in
            guard let self, let item = self.linesByID[lineID] else { return nil }
            return cv.dequeueConfiguredReusableCell(using: self.cellRegistration, for: indexPath, item: item)
        }

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.reconfigureVisible()
        }

        applySnapshot(initial: true)
    }

    func updateLines(_ lines: [DiffLineItem]) {
        var nextMap: [String: DiffLineItem] = [:]
        var nextIDs: [String] = []
        for line in lines where nextMap[line.id] == nil {
            nextMap[line.id] = line
            nextIDs.append(line.id)
        }
        guard nextIDs != orderedIDs else { return }
        linesByID = nextMap
        orderedIDs = nextIDs
        if isViewLoaded {
            applySnapshot(initial: false)
        }
    }

    private func applySnapshot(initial: Bool) {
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
        guard var snapshot = dataSource?.snapshot() else { return }
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: false)
    }
}

struct NativeDiffCollectionRepresentable: UIViewControllerRepresentable {
    let lines: [DiffLineItem]

    func makeUIViewController(context: Context) -> NativeDiffViewController {
        let vc = NativeDiffViewController()
        vc.updateLines(lines)
        return vc
    }

    func updateUIViewController(_ uiViewController: NativeDiffViewController, context: Context) {
        uiViewController.updateLines(lines)
    }
}
