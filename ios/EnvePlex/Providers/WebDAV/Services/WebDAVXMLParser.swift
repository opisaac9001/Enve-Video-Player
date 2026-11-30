import Foundation

// Parses a PROPFIND multistatus body into raw entries. Namespace-agnostic
// (handles d:/D:/lp1: prefixes). Ported from Enve's WebDAVResponseParser,
// stripped of audiobook grouping — one row per file/folder.
struct WebDAVEntry {
    var href: String
    var name: String?
    var isDirectory: Bool
    var size: Int64?
    var modifiedDate: Date?
    var mimeType: String?
}

final class WebDAVXMLParser: NSObject, XMLParserDelegate {
    private let parser: XMLParser
    private var entries: [WebDAVEntry] = []
    private var current: WebDAVEntry?
    private var currentText = ""

    init(data: Data) {
        self.parser = XMLParser(data: data)
        super.init()
        parser.delegate = self
    }

    func parse() throws -> [WebDAVEntry] {
        guard parser.parse() else {
            if let e = parser.parserError as NSError?,
               e.domain == "NSXMLParserErrorDomain", e.code == 111 {
                throw WebDAVError.emptyResponse
            }
            throw WebDAVError.parseFailed
        }
        return entries
    }

    private func local(_ name: String, _ qName: String?) -> String {
        let raw = (qName?.isEmpty == false ? qName! : name)
        return (raw.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).last
            .map(String.init) ?? raw).lowercased()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        currentText = ""
        switch local(elementName, qName) {
        case "response": current = WebDAVEntry(href: "", name: nil, isDirectory: false, size: nil, modifiedDate: nil, mimeType: nil)
        case "collection": current?.isDirectory = true
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        let text = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch local(elementName, qName) {
        case "href":
            current?.href = text.removingPercentEncoding ?? text
        case "displayname":
            if !text.isEmpty { current?.name = text }
        case "getcontentlength":
            current?.size = Int64(text)
        case "getcontenttype":
            current?.mimeType = text
        case "getlastmodified":
            let f = DateFormatter()
            f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            f.locale = Locale(identifier: "en_US_POSIX")
            current?.modifiedDate = f.date(from: text)
        case "response":
            if var e = current {
                if e.name == nil || e.name?.isEmpty == true {
                    let trimmed = e.href.hasSuffix("/") ? String(e.href.dropLast()) : e.href
                    e.name = (trimmed as NSString).lastPathComponent
                }
                if e.href.hasSuffix("/") { e.isDirectory = true }
                if let m = e.mimeType?.lowercased(),
                   m.contains("directory") || m.contains("collection") || m == "httpd/unix-directory" {
                    e.isDirectory = true
                }
                entries.append(e)
            }
            current = nil
        default:
            break
        }
    }
}
