import SwiftUI
import AppKit
import PDFKit

final class MergeModel: ObservableObject {
    static let shared = MergeModel()

    struct Doc: Identifiable {
        let id = UUID()
        let url: URL
        let pdf: PDFDocument
        let letter: String
        let color: Color
        let thumbs: [NSImage]
    }

    struct PageRef: Identifiable, Hashable {
        let id = UUID()
        let docID: UUID
        let index: Int
    }

    @Published var docs: [Doc] = []
    @Published var order: [PageRef] = []
    @Published var name = "Merged"

    private static let colors = ["#0A84FF", "#FF9F0A", "#30D158", "#FF375F", "#BF5AF2", "#64D2FF", "#FFD60A"]

    func add(_ urls: [URL]) {
        for url in urls where url.pathExtension.lowercased() == "pdf" {
            guard let pdf = PDFDocument(url: url) else { continue }
            let n = docs.count
            let letter = String(UnicodeScalar(UInt8(65 + n % 26)))
            let thumbs = (0..<pdf.pageCount).map { i in
                pdf.page(at: i)?.thumbnail(of: CGSize(width: 124, height: 160), for: .mediaBox) ?? NSImage()
            }
            docs.append(Doc(url: url, pdf: pdf, letter: letter,
                            color: Color(hex: MergeModel.colors[n % MergeModel.colors.count]), thumbs: thumbs))
        }
    }

    func doc(_ id: UUID) -> Doc? { docs.first { $0.id == id } }

    func position(of doc: Doc, page: Int) -> Int? {
        order.firstIndex { $0.docID == doc.id && $0.index == page }.map { $0 + 1 }
    }

    func toggle(_ doc: Doc, page: Int) {
        if let i = order.firstIndex(where: { $0.docID == doc.id && $0.index == page }) {
            order.remove(at: i)
        } else {
            order.append(PageRef(docID: doc.id, index: page))
        }
    }

    func selectAll(_ doc: Doc) {
        for i in 0..<doc.pdf.pageCount where position(of: doc, page: i) == nil {
            order.append(PageRef(docID: doc.id, index: i))
        }
    }

    func selectNone(_ doc: Doc) { order.removeAll { $0.docID == doc.id } }

    func remove(_ doc: Doc) {
        selectNone(doc)
        docs.removeAll { $0.id == doc.id }
    }

    func clear() {
        docs = []
        order = []
    }

    func merge() throws -> URL {
        guard let first = docs.first else { throw ConvertError("Add a PDF first.") }
        let out = PDFDocument()
        for ref in order {
            guard let doc = doc(ref.docID), let page = doc.pdf.page(at: ref.index)?.copy() as? PDFPage else { continue }
            out.insert(page, at: out.pageCount)
        }
        guard out.pageCount > 0 else { throw ConvertError("Pick at least one page.") }
        let cleanName = name.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ".pdf", with: "")
        let url = Converter.uniqueURL(dir: first.url.deletingLastPathComponent(),
                                      base: cleanName.isEmpty ? "Merged" : cleanName, ext: "pdf")
        guard out.write(to: url) else { throw ConvertError("Couldn't save the merged PDF.") }
        return url
    }
}

struct PDFMergeView: View {
    @ObservedObject private var model = MergeModel.shared
    @State private var dragging: MergeModel.PageRef?

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(title: "PDF Merge") {
                if !model.docs.isEmpty {
                    Button { model.clear() } label: { Label("Start over", systemImage: "arrow.counterclockwise") }
                        .buttonStyle(PillButton())
                }
            }
            if model.docs.isEmpty {
                DropZone(title: "Drop PDFs here", subtitle: "or click to choose. Add as many as you like.",
                         types: [.pdf], symbol: "doc.on.doc") {
                    model.add($0)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(model.docs) { doc in DocCard(doc: doc) }
                        DropZone(title: "Add PDF", subtitle: "Drop or click", types: [.pdf], height: 196, symbol: "plus") {
                            model.add($0)
                        }
                        .frame(width: 96)
                    }
                }
                .frame(height: 196)
                orderBar.padding(.top, 8)
            }
        }
        .frame(width: UI.width)
    }

    private var orderBar: some View {
        Card(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label("Merge order", systemImage: "list.number").font(.app(size: 11.5, weight: .semibold))
                    Text("Drag to reorder · click to remove").font(.app(size: 9.5)).foregroundStyle(UI.faint)
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: "pencil").font(.app(size: 9.5)).foregroundStyle(UI.faint)
                        TextField("Merged", text: $model.name)
                            .textFieldStyle(.plain)
                            .font(.app(size: 11))
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.well))
                    .frame(width: 110)
                }
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if model.order.isEmpty {
                                Text("Click pages above to add them here.").font(.app(size: 11)).foregroundStyle(UI.faint)
                                    .frame(height: 44)
                            }
                            ForEach(model.order) { ref in
                                if let doc = model.doc(ref.docID) {
                                    OrderChip(doc: doc, index: ref.index)
                                        .onTapGesture { model.order.removeAll { $0.id == ref.id } }
                                        .onDrag {
                                            dragging = ref
                                            return NSItemProvider(object: ref.id.uuidString as NSString)
                                        }
                                        .onDrop(of: [.text], delegate: ReorderDelegate(item: ref, items: $model.order, dragging: $dragging))
                                }
                            }
                        }
                        .padding(2)
                    }
                    .frame(height: 50)
                    Button {
                        do {
                            let url = try model.merge()
                            PanelController.shared.showToast(Toast(title: "Saved \(url.lastPathComponent)",
                                                                   detail: "\(model.order.count) pages", reveal: url), duration: 6)
                        } catch {
                            PanelController.shared.showToast(Toast(title: "Couldn't merge", detail: error.localizedDescription))
                        }
                    } label: {
                        Label("Merge \(model.order.count)", systemImage: "arrow.triangle.merge")
                    }
                    .buttonStyle(PrimaryButton())
                    .fixedSize()
                    .disabled(model.order.isEmpty)
                }
            }
        }
    }
}

private struct DocCard: View {
    @ObservedObject private var model = MergeModel.shared
    let doc: MergeModel.Doc

    var body: some View {
        let selected = model.order.filter { $0.docID == doc.id }.count
        Card(padding: 8) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(doc.letter).font(.app(size: 9.5, weight: .bold))
                        .frame(width: 16, height: 16)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(doc.color))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(doc.url.lastPathComponent).font(.app(size: 11, weight: .semibold)).lineLimit(1)
                        Text("\(doc.pdf.pageCount) pages · \(selected) picked").font(.app(size: 9.5)).foregroundStyle(UI.dim)
                    }
                    Spacer(minLength: 2)
                    Menu {
                        Button("Pick all pages") { model.selectAll(doc) }
                        Button("Pick none") { model.selectNone(doc) }
                        Divider()
                        Button("Remove this PDF") { model.remove(doc) }
                    } label: {
                        Image(systemName: "ellipsis").font(.app(size: 11))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(40), spacing: 10), count: 4), spacing: 18) {
                        ForEach(0..<doc.thumbs.count, id: \.self) { i in
                            PageThumb(image: doc.thumbs[i], number: i + 1, order: model.position(of: doc, page: i), color: doc.color)
                                .onTapGesture { withAnimation(.easeOut(duration: 0.12)) { model.toggle(doc, page: i) } }
                        }
                    }
                    .padding(.horizontal, 4).padding(.top, 8).padding(.bottom, 16)
                }
                .frame(height: 150)
            }
        }
        .frame(width: 222, height: 196, alignment: .top)
    }
}

private struct PageThumb: View {
    let image: NSImage
    let number: Int
    let order: Int?
    let color: Color

    var body: some View {
        Image(nsImage: image)
            .resizable().aspectRatio(contentMode: .fit)
            .frame(width: 40, height: 52)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .padding(1.5)
            .overlay(RoundedRectangle(cornerRadius: 5.5, style: .continuous).strokeBorder(order != nil ? color : .clear, lineWidth: 1.5))
            .opacity(order != nil ? 1 : 0.6)
            .overlay(alignment: .topTrailing) {
                if let order {
                    Text("\(order)").font(.app(size: 8.5, weight: .heavy))
                        .frame(width: 15, height: 15)
                        .background(Circle().fill(color))
                        .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 1.5))
                        .offset(x: 5, y: -5)
                }
            }
            .overlay(alignment: .bottom) {
                Text("\(number)").font(.app(size: 8.5)).foregroundStyle(UI.faint).offset(y: 12)
            }
            .contentShape(Rectangle())
    }
}

private struct OrderChip: View {
    let doc: MergeModel.Doc
    let index: Int

    var body: some View {
        ZStack(alignment: .bottom) {
            Image(nsImage: doc.thumbs[index]).resizable().aspectRatio(contentMode: .fit)
                .frame(width: 34, height: 44)
                .background(Color.white)
            Text("\(doc.letter)\(index + 1)").font(.app(size: 8.5, weight: .bold))
                .foregroundStyle(doc.color)
                .padding(.horizontal, 3)
                .background(Color.white.opacity(0.9))
                .padding(.bottom, 2)
        }
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(doc.color, lineWidth: 1.5))
    }
}
