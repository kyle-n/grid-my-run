import ImageIO
import PhotosUI
import UIKit
import UniformTypeIdentifiers

final class RunViewController: UIViewController {
    private let scrollView = UIScrollView()
    private let mapPreview = UIImageView()
    private let photoButton = UIButton(type: .system)
    private let directionsView = UITextView()
    private let directionsPlaceholder = UILabel()
    private let exportButton = UIButton(type: .system)
    private let statusLabel = UILabel()

    private var map: UIImage?
    private lazy var mapPreviewHeight = mapPreview.heightAnchor.constraint(equalToConstant: 170)
    private var photoRequest: Progress?
    private var photoSelectionID: UUID?
    private var isExporting = false
    private var exportDirectory: URL?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.tintColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.35, green: 0.83, blue: 0.73, alpha: 1)
                : UIColor(red: 0.02, green: 0.37, blue: 0.31, alpha: 1)
        }
        configureLayout()
        updateControls()
    }

    private func configureLayout() {
        let title = UILabel()
        title.text = "Grid My Run"
        title.font = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(
            for: .systemFont(ofSize: 38, weight: .bold)
        )
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        title.accessibilityTraits.insert(.header)

        let mapLabel = sectionLabel("Route map")
        mapPreview.backgroundColor = .secondarySystemBackground
        mapPreview.layer.cornerRadius = 14
        mapPreview.clipsToBounds = true
        mapPreview.contentMode = .scaleAspectFit
        mapPreview.isHidden = true
        mapPreview.accessibilityLabel = "Selected route map"
        mapPreview.isAccessibilityElement = true

        photoButton.addTarget(self, action: #selector(choosePhoto), for: .touchUpInside)

        let directionsLabel = sectionLabel("Directions")
        directionsView.font = .preferredFont(forTextStyle: .body)
        directionsView.adjustsFontForContentSizeCategory = true
        directionsView.allowsEditingTextAttributes = true
        directionsView.backgroundColor = .secondarySystemBackground
        directionsView.layer.cornerRadius = 14
        directionsView.textContainerInset = UIEdgeInsets(top: 14, left: 12, bottom: 14, right: 12)
        directionsView.keyboardDismissMode = .interactive
        directionsView.accessibilityLabel = "Directions"
        directionsView.delegate = self
        directionsView.heightAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true

        let done = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.directionsView.resignFirstResponder()
        })
        let toolbar = UIToolbar()
        toolbar.items = [UIBarButtonItem(systemItem: .flexibleSpace), done]
        toolbar.sizeToFit()
        directionsView.inputAccessoryView = toolbar

        directionsPlaceholder.text = "Paste or type your route directions"
        directionsPlaceholder.font = .preferredFont(forTextStyle: .body)
        directionsPlaceholder.adjustsFontForContentSizeCategory = true
        directionsPlaceholder.textColor = .secondaryLabel
        directionsPlaceholder.numberOfLines = 0
        directionsPlaceholder.isAccessibilityElement = false
        directionsPlaceholder.isUserInteractionEnabled = false
        directionsPlaceholder.translatesAutoresizingMaskIntoConstraints = false

        let editor = UIView()
        directionsView.translatesAutoresizingMaskIntoConstraints = false
        editor.addSubview(directionsView)
        editor.addSubview(directionsPlaceholder)
        NSLayoutConstraint.activate([
            directionsView.topAnchor.constraint(equalTo: editor.topAnchor),
            directionsView.leadingAnchor.constraint(equalTo: editor.leadingAnchor),
            directionsView.trailingAnchor.constraint(equalTo: editor.trailingAnchor),
            directionsView.bottomAnchor.constraint(equalTo: editor.bottomAnchor),
            directionsPlaceholder.topAnchor.constraint(equalTo: editor.topAnchor, constant: 14),
            directionsPlaceholder.leadingAnchor.constraint(equalTo: editor.leadingAnchor, constant: 17),
            directionsPlaceholder.trailingAnchor.constraint(equalTo: editor.trailingAnchor, constant: -17),
            directionsPlaceholder.bottomAnchor.constraint(lessThanOrEqualTo: editor.bottomAnchor, constant: -14),
        ])

        exportButton.addTarget(self, action: #selector(exportDocument), for: .touchUpInside)
        statusLabel.font = .preferredFont(forTextStyle: .footnote)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.textColor = .secondaryLabel
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.isHidden = true

        let mapSection = UIStackView(arrangedSubviews: [mapLabel, mapPreview, photoButton])
        mapSection.axis = .vertical
        mapSection.spacing = 10

        let directionsSection = UIStackView(arrangedSubviews: [directionsLabel, editor])
        directionsSection.axis = .vertical
        directionsSection.spacing = 10

        let exportSection = UIStackView(arrangedSubviews: [exportButton, statusLabel])
        exportSection.axis = .vertical
        exportSection.spacing = 10

        let form = UIStackView(arrangedSubviews: [title, mapSection, directionsSection, exportSection])
        form.axis = .vertical
        form.spacing = 24
        form.translatesAutoresizingMaskIntoConstraints = false

        scrollView.keyboardDismissMode = .interactive
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        scrollView.addSubview(form)

        let safeArea = view.safeAreaLayoutGuide
        let preferredWidth = form.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -40)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: safeArea.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            form.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 24),
            form.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            form.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 20),
            form.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -20),
            form.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
            form.widthAnchor.constraint(lessThanOrEqualToConstant: 540),
            form.widthAnchor.constraint(lessThanOrEqualTo: scrollView.frameLayoutGuide.widthAnchor, constant: -40),
            preferredWidth,
        ])
    }

    private func sectionLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.accessibilityTraits.insert(.header)
        return label
    }

    private func updateControls() {
        var photo = UIButton.Configuration.tinted()
        photo.title = map == nil ? "Choose Map Photo" : "Change Map Photo"
        photo.image = UIImage(systemName: "photo")
        photo.imagePadding = 8
        photo.buttonSize = .large
        photo.showsActivityIndicator = photoSelectionID != nil
        photoButton.configuration = photo
        photoButton.isEnabled = !isExporting

        var export = UIButton.Configuration.filled()
        export.title = isExporting ? "Creating Files…" : "Save Word Document and PNGs"
        export.image = UIImage(systemName: "square.and.arrow.down")
        export.imagePadding = 8
        export.buttonSize = .large
        export.showsActivityIndicator = isExporting
        exportButton.configuration = export
        exportButton.isEnabled = map != nil && photoSelectionID == nil && !isExporting
            && !directionsView.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        directionsPlaceholder.isHidden = !directionsView.text.isEmpty
        directionsView.isEditable = !isExporting
    }

    @objc private func choosePhoto() {
        view.endEditing(true)
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        present(picker, animated: true)
    }

    @objc private func exportDocument() {
        guard let map, exportButton.isEnabled else { return }
        view.endEditing(true)
        let directions = NSAttributedString(attributedString: directionsView.attributedText)
        showStatus(nil)
        isExporting = true
        updateControls()

        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try RunExport.makeFiles(map: map, directions: directions) }
            }.value

            guard let self else {
                if case let .success(urls) = result, let directory = urls.first?.deletingLastPathComponent() {
                    try? FileManager.default.removeItem(at: directory)
                }
                return
            }

            isExporting = false
            updateControls()

            switch result {
            case let .success(urls):
                exportDirectory = urls.first?.deletingLastPathComponent()
                let picker = UIDocumentPickerViewController(forExporting: urls, asCopy: true)
                picker.delegate = self
                present(picker, animated: true)
            case let .failure(error):
                showError(title: "Couldn’t Create Document", message: error.localizedDescription)
            }
        }
    }

    private func showStatus(_ message: String?) {
        statusLabel.text = message
        statusLabel.isHidden = message == nil
        if let message {
            UIAccessibility.post(notification: .announcement, argument: message)
        }
    }

    private func showError(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

extension RunViewController: UITextViewDelegate {
    func textViewDidChange(_ textView: UITextView) {
        showStatus(nil)
        updateControls()
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        DispatchQueue.main.async { [weak self] in self?.revealDirections() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if directionsView.isFirstResponder {
            revealDirections()
        }
    }

    private func revealDirections() {
        scrollView.scrollRectToVisible(directionsView.convert(directionsView.bounds, to: scrollView), animated: false)
    }
}

extension RunViewController: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider else { return }

        photoRequest?.cancel()
        let selectionID = UUID()
        photoSelectionID = selectionID
        showStatus(nil)
        updateControls()

        let imageType = provider.registeredContentTypes.first(where: { $0.conforms(to: .image) }) ?? .image
        photoRequest = provider.loadFileRepresentation(for: imageType, openInPlace: false) { [weak self] url, _, _ in
            // The provider's file is valid only during this callback.
            let loadedMap = url.flatMap { url -> UIImage? in
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                          kCGImageSourceCreateThumbnailFromImageAlways: true,
                          kCGImageSourceCreateThumbnailWithTransform: true,
                          kCGImageSourceThumbnailMaxPixelSize: 1080,
                          kCGImageSourceDecodeRequest: kCGImageSourceDecodeToSDR,
                      ] as CFDictionary) else { return nil }
                return UIImage(cgImage: image)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, photoSelectionID == selectionID else { return }
                photoRequest = nil
                photoSelectionID = nil
                if let loadedMap {
                    map = loadedMap
                    mapPreview.image = loadedMap
                    mapPreview.isHidden = false
                    mapPreviewHeight.isActive = true
                } else {
                    showError(title: "Couldn’t Load Photo", message: "Try choosing the map photo again.")
                }
                updateControls()
            }
        }
    }
}

extension RunViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        removeTemporaryExport()
        if !urls.isEmpty {
            showStatus("Saved to Files")
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        removeTemporaryExport()
    }

    private func removeTemporaryExport() {
        guard let exportDirectory else { return }
        try? FileManager.default.removeItem(at: exportDirectory)
        self.exportDirectory = nil
    }
}
