import SwiftUI

struct OpenSourceLibraryCatalog: Decodable {
    let libraries: [OpenSourceLibrary]
    let licenses: [String: OpenSourceLicense]

    static func load(from bundle: Bundle = .main) -> OpenSourceLibraryCatalog {
        let url = bundle.url(forResource: "open-source-licenses", withExtension: "json", subdirectory: "Resources/Licenses")
            ?? bundle.url(forResource: "open-source-licenses", withExtension: "json", subdirectory: "Licenses")
            ?? bundle.url(forResource: "open-source-licenses", withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url) else {
            return OpenSourceLibraryCatalog(libraries: [], licenses: [:])
        }
        return (try? decode(data)) ?? OpenSourceLibraryCatalog(libraries: [], licenses: [:])
    }

    static func decode(_ data: Data) throws -> OpenSourceLibraryCatalog {
        let catalog = try JSONDecoder().decode(OpenSourceLibraryCatalog.self, from: data)
        let sorted = catalog.libraries.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return OpenSourceLibraryCatalog(libraries: sorted, licenses: catalog.licenses)
    }

    init(libraries: [OpenSourceLibrary], licenses: [String: OpenSourceLicense]) {
        self.libraries = libraries
        self.licenses = licenses
    }

    func licenseNames(for library: OpenSourceLibrary) -> String {
        library.licenses.map { licenses[$0]?.name ?? $0 }.joined(separator: ", ")
    }
}

struct OpenSourceLibrary: Decodable, Identifiable, Hashable {
    struct Party: Decodable, Hashable {
        let name: String?
    }

    let uniqueId: String
    let artifactVersion: String?
    let name: String
    let description: String?
    let website: String?
    let organization: Party?
    let licenses: [String]

    var id: String { uniqueId }
}

struct OpenSourceLicense: Decodable, Hashable {
    let name: String
    let url: String?
    let content: String?

    static func reflow(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { paragraph in
                paragraph
                    .split(separator: "\n", omittingEmptySubsequences: true)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .joined(separator: " ")
            }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }
}

struct OpenSourceLicensesView: View {
    private let catalog = OpenSourceLibraryCatalog.load()

    var body: some View {
        Form {
            Section {
                Text("Cupcake is built with the following open source software.")
                    .foregroundStyle(.secondary)
            }
            Section("Libraries") {
                ForEach(catalog.libraries) { library in
                    NavigationLink {
                        OpenSourceLicenseDetailView(library: library, catalog: catalog)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(library.name)
                            Text([library.artifactVersion, catalog.licenseNames(for: library)].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("openSourceLicenseRow_\(library.uniqueId)")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Open Source Licenses")
    }
}

struct OpenSourceLicenseDetailView: View {
    let library: OpenSourceLibrary
    let catalog: OpenSourceLibraryCatalog

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    if let version = library.artifactVersion {
                        Text(version.first?.isNumber == true ? "Version \(version)" : "Revision \(version)")
                    }
                    if let author = library.organization?.name {
                        Text(author)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)

                if let description = library.description {
                    Text(description)
                }
                if let website = library.website, let url = URL(string: website) {
                    Link("Website", destination: url)
                }

                ForEach(library.licenses, id: \.self) { key in
                    let license = catalog.licenses[key]
                    Divider()
                    Text(license?.name ?? key)
                        .font(.headline)
                    if let content = license?.content {
                        Text(OpenSourceLicense.reflow(content))
                            .font(.callout)
                            .textSelection(.enabled)
                    }
                    if let link = license?.url, let url = URL(string: link) {
                        Link(license?.content == nil ? "View license terms" : "License on the web", destination: url)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .accessibilityIdentifier("openSourceLicenseDetail")
        .navigationTitle(library.name)
    }
}
