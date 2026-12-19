import Foundation

nonisolated enum ContentError: Error, Equatable {
    case missing(file: String)
    case malformed(file: String, detail: String)
}

/// Reads the bundled data files, which Xcode copies flat into the bundle root.
nonisolated enum ContentLoader {
    static func decode<T: Decodable>(_ type: T.Type, from data: Data, file: String) throws(ContentError) -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw .malformed(file: file, detail: describe(error))
        }
    }

    static func load<T: Decodable>(_ type: T.Type, file: String, bundle: Bundle = .main) throws(ContentError) -> T {
        let name = (file as NSString).deletingPathExtension
        let ext = (file as NSString).pathExtension
        guard let url = bundle.url(forResource: name, withExtension: ext) else { throw .missing(file: file) }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw .malformed(file: file, detail: error.localizedDescription)
        }
        return try decode(type, from: data, file: file)
    }

    /// "Expected Int but found a string (at [12].domain)" rather than DecodingError's dump.
    private static func describe(_ error: any Error) -> String {
        guard let error = error as? DecodingError else { return error.localizedDescription }
        let context: DecodingError.Context
        switch error {
        case .typeMismatch(_, let c), .valueNotFound(_, let c), .keyNotFound(_, let c), .dataCorrupted(let c):
            context = c
        @unknown default:
            return String(describing: error)
        }
        let path = context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
        return path.isEmpty ? context.debugDescription : "\(context.debugDescription) (at \(path))"
    }
}
