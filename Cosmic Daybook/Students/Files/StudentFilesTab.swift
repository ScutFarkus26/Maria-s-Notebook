import OSLog
import SwiftUI
import UniformTypeIdentifiers
import CoreData

enum DocumentSortOption {
    case dateDesc
    case dateAsc
    case title
}

struct StudentFilesTab: View {
    static let logger = Logger.students

    let student: CDStudent

    @Environment(\.managedObjectContext) private var managedObjectContext
    @Environment(SaveCoordinator.self) private var saveCoordinator

    var repository: DocumentRepository {
        DocumentRepository(context: managedObjectContext, saveCoordinator: saveCoordinator)
    }

    @State private var showFileImporter = false
    @State var selectedImportData: ImportDataWrapper?
    @State var documentToRename: CDDocument?
    @State var showRenameAlert = false
    @State var renameTitleText = ""
    @State private var previewURL: URL?
    @State private var sortOption: DocumentSortOption = .dateDesc
    @State private var filterCategory: String?

    /// Her files, fetched once and kept current by the fetch itself. This
    /// read `student.documents`, a fresh fetch on every read, two or three
    /// times per draw.
    @FetchRequest private var allDocumentResults: FetchedResults<CDDocument>

    init(student: CDStudent) {
        self.student = student
        _allDocumentResults = FetchRequest(
            sortDescriptors: [NSSortDescriptor(keyPath: \CDDocument.uploadDate, ascending: false)],
            predicate: NSPredicate(format: "studentID == %@", student.id?.uuidString ?? "")
        )
    }

    struct ImportDataWrapper: Identifiable {
        let id = UUID()
        let url: URL
        let data: Data
    }

    private var allDocuments: [CDDocument] {
        Array(allDocumentResults)
    }

    private var documents: [CDDocument] {
        var filtered = allDocuments

        // Filter by category if set
        if let category = filterCategory {
            filtered = filtered.filter { $0.category == category }
        }

        // Sort based on option
        switch sortOption {
        case .dateDesc:
            filtered.sort { ($0.uploadDate ?? .distantPast) > ($1.uploadDate ?? .distantPast) }
        case .dateAsc:
            filtered.sort { ($0.uploadDate ?? .distantPast) < ($1.uploadDate ?? .distantPast) }
        case .title:
            filtered.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }

        return filtered
    }

    private var uniqueCategories: [String] {
        let categories = Set(allDocuments.map(\.category))
        return Array(categories).sorted()
    }

    private let columns = [
        GridItem(.adaptive(minimum: 200), spacing: 16)
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    filesToolbar

                    if allDocuments.isEmpty {
                        ContentUnavailableView(
                            "No files yet",
                            systemImage: "folder",
                            description: Text("Add a file to get started")
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    } else if documents.isEmpty {
                        ContentUnavailableView(
                            "No matching files",
                            systemImage: "magnifyingglass",
                            description: Text("Try adjusting your filter or sort options")
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    } else {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(documents) { document in
                                DocumentCard(
                                    document: document,
                                    onOpen: { url in
                                        previewURL = url
                                    },
                                    onDelete: {
                                        deleteDocument(document)
                                    },
                                    onRename: {
                                        renameDocument(document)
                                    }
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 20)
            }
            .dropDestination(for: URL.self) { items, _ in
                return handleDrop(items)
            }
        }
        #if os(iOS)
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: false
        ) { result in
            handleFileImport(result)
        }
        #endif
        .sheet(item: $selectedImportData) { wrapper in
            DocumentImportSheet(
                pdfURL: wrapper.url,
                pdfData: wrapper.data,
                student: student,
                onSave: {
                    // The fetch request picks up the new file by itself.
                }
            )
        }
        .sheet(isPresented: $showRenameAlert) {
            renameSheet
        }
        .onChange(of: previewURL) { _, newURL in
            if let url = newURL {
                openDocumentInDefaultApp(url)
                // Cleared, so tapping the same card again opens it again.
                previewURL = nil
            }
        }
    }

    private var filesToolbar: some View {
        HStack {
            Text("Files")
                .font(.headline)
            Spacer()

            filesFilterSortMenu

            Button {
                #if os(macOS)
                presentMacOpenPanel()
                #else
                showFileImporter = true
                #endif
            } label: {
                Label("Add File", systemImage: SFSymbol.Action.plusCircleFill)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var filesFilterSortMenu: some View {
        Menu {
            Section("Filter by") {
                Button {
                    filterCategory = nil
                } label: {
                    Label("All", systemImage: SFSymbol.CDDocument.folder)
                    if filterCategory == nil {
                        Image(systemName: "checkmark")
                    }
                }

                ForEach(uniqueCategories, id: \.self) { category in
                    Button {
                        filterCategory = category
                    } label: {
                        Text(category)
                        if filterCategory == category {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }

            Section("Sort by") {
                Button {
                    sortOption = .dateDesc
                } label: {
                    Label("Date (Newest)", systemImage: SFSymbol.Time.calendar)
                    if sortOption == .dateDesc {
                        Image(systemName: "checkmark")
                    }
                }

                Button {
                    sortOption = .dateAsc
                } label: {
                    Label("Date (Oldest)", systemImage: SFSymbol.Time.calendar)
                    if sortOption == .dateAsc {
                        Image(systemName: "checkmark")
                    }
                }

                Button {
                    sortOption = .title
                } label: {
                    Label("Title", systemImage: SFSymbol.Text.textformat)
                    if sortOption == .title {
                        Image(systemName: "checkmark")
                    }
                }
            }
        } label: {
            Label("Filter & Sort", systemImage: SFSymbol.Search.lineHorizontal3DecreaseCircle)
        }
        .buttonStyle(.bordered)
    }
}

private enum StudentFilesTabPreviewFactory {
    static func makeView() -> some View {
        let stack = CoreDataStack.preview
        let context = stack.viewContext
        let student = CDStudent(context: context)
        student.id = UUID()
        student.firstName = "Alan"
        student.lastName = "Turing"
        student.birthday = Date(timeIntervalSince1970: 0)
        student.level = .upper
        try? context.save()
        return StudentFilesTab(student: student)
            .previewEnvironment()
            .padding()
    }
}

// The `#Preview` closure is expanded and type-checked in every compiler job
// for the module; a private view is checked once, in this file's job.
private struct StudentFilesTabPreview: View {
    var body: some View {
        StudentFilesTabPreviewFactory.makeView()
    }
}

#Preview {
    StudentFilesTabPreview()
}
