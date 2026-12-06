import AppKit
import PDFKit
import SwiftUI

@MainActor
enum PDFActions {
    static let all: [ShelfAction] = [
        ShelfAction(id: "mergePDF", titleKey: "Combine PDFs", symbol: "doc.on.doc.fill", group: .pdf,
                    accepts: { $0.isPDF }, minCount: 2, long: true) { items, _ in
            let urls = items.map(\.url)
            let dest = Outputs.url(near: urls.first, name: L("Combined"), ext: "pdf")
            try await Task.detached {
                let out = PDFDocument()
                for url in urls {
                    guard let doc = PDFDocument(url: url) else { throw ImageOps.Failure.unreadable(url.lastPathComponent) }
                    for i in 0..<doc.pageCount { if let page = doc.page(at: i) { out.insert(page, at: out.pageCount) } }
                }
                guard out.write(to: dest) else { throw ImageOps.Failure.unwritable }
            }.value
            return .outputs([dest])
        },
        ShelfAction(id: "protectPDF", titleKey: "Add Password…", symbol: "lock.doc", group: .pdf,
                    accepts: { $0.isPDF }) { items, _ in
            let model = PasswordModel()
            let ok = await Prompt.ask(title: L("Protect PDF"), okTitle: L("Protect"), canSubmit: { model.valid }) {
                PasswordView(model: model)
            }
            guard ok else { return .cancelled }
            let password = model.password
            var outs: [URL] = []
            for item in items {
                guard let doc = PDFDocument(url: item.url) else { throw ImageOps.Failure.unreadable(item.name) }
                let dest = Outputs.url(near: item.url, name: "\(Outputs.stem(item.url)) (\(L("protected")))", ext: "pdf")
                guard doc.write(to: dest, withOptions: [.userPasswordOption: password, .ownerPasswordOption: password]) else {
                    throw ImageOps.Failure.unwritable
                }
                outs.append(dest)
            }
            return .outputs(outs)
        },
    ]
}

@MainActor
private final class PasswordModel: ObservableObject {
    @Published var password = ""
    @Published var confirm = ""
    var valid: Bool { !password.isEmpty && password == confirm }
}

private struct PasswordView: View {
    @ObservedObject var model: PasswordModel
    var body: some View {
        Form {
            SecureField(L("Password"), text: $model.password)
            SecureField(L("Confirm"), text: $model.confirm)
            if !model.confirm.isEmpty && model.password != model.confirm {
                Text(L("Passwords don't match")).font(.caption).foregroundStyle(.red)
            }
            Text(L("A protected copy is saved next to the original.")).font(.caption).foregroundStyle(.secondary)
        }
    }
}
