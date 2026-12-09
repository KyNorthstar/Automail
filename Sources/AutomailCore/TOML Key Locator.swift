//
//  TOML Key Locator.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//



/// Finds the line that defines a key in TOML text, so that a message about a setting can name its line.
///
/// The TOML parser gives a line only for a syntax error. Automail also names the line of an unknown setting or a value that is not valid, so it finds that line with this type.
///
/// This type reads only the parts of the text that it needs: table headers, keys, and the values that it must skip.
/// Use it only for text that a TOML parser accepted.
///
/// ```swift
/// let locator = TomlKeyLocator("[batch]\nsize = 50\n")
/// locator.line(of: ["batch", "size"])  // 2
/// ```
struct TomlKeyLocator {
    
    /// The line number, from `1`, of each table and key that the text defines.
    private let lines: [[String] : Int]
    
    
    /// Reads the keys and tables in TOML text.
    init(_ text: String) {
        var scanner = TomlScanner(text)
        self.lines = scanner.keyLines()
    }
    
    
    /// The line that defines a key, from `1`.
    ///
    /// If the text does not define the key on a line of its own (e.g. in an inline table), this gives the line of the nearest table that contains the key.
    ///
    /// - Parameter path: The names of the tables and the key, e.g. `["batch", "size"]`
    /// - Returns: The line, or `nil` if the text does not mention the key or one of its tables
    func line(of path: [String]) -> Int? {
        path.indices
            .reversed()
            .lazy
            .compactMap { lastIndex in lines[Array(path[...lastIndex])] }
            .first
    }
}



/// Reads TOML text one Unicode scalar at a time, and counts lines.
private struct TomlScanner {
    
    /// The text.
    private let scalars: [Unicode.Scalar]
    
    /// The position of the next scalar to read.
    private var index = 0
    
    /// The line of the next scalar, from `1`.
    private var line = 1
    
    
    /// Prepares to read the given text.
    init(_ text: String) {
        self.scalars = Array(text.unicodeScalars)
    }
    
    
    /// Reads all of the text, and gives the line of each table and key that it defines.
    mutating func keyLines() -> [[String] : Int] {
        var lines: [[String] : Int] = [:]
        var table: [String] = []
        
        if "\u{FEFF}" == current {
            advance()
        }
        
        while nil != current {
            skipSpacesAndTabs()
            
            switch current {
            case "\n", "\r":
                advance()
                
            case "#":
                skipRestOfLine()
                
            case "[":
                let headerLine = line
                advance()
                if "[" == current {
                    advance()
                }
                
                table = readKeyPath()
                lines[table] = lines[table] ?? headerLine
                skipRestOfLine()
                
            default:
                let keyLine = line
                let key = readKeyPath()
                skipSpacesAndTabs()
                
                if "=" == current, false == key.isEmpty {
                    advance()
                    (1...key.count)
                        .map { table + key.prefix($0) }
                        .forEach { lines[$0] = lines[$0] ?? keyLine }
                    skipValue()
                }
                
                skipRestOfLine()
            }
        }
        
        return lines
    }
}



// MARK: - Reading

private extension TomlScanner {
    
    /// The next scalar, or `nil` at the end of the text.
    var current: Unicode.Scalar? {
        scalars.indices.contains(index) ? scalars[index] : nil
    }
    
    
    /// Whether the text at the current position starts with the given text.
    func isAt(_ text: String) -> Bool {
        scalars[index...].starts(with: text.unicodeScalars)
    }
    
    
    /// Moves to the next scalar, and counts the line break if there is one.
    mutating func advance(by count: Int = 1) {
        for _ in 0..<count where nil != current {
            if "\n" == current {
                line += 1
            }
            
            index += 1
        }
    }
    
    
    /// Moves past spaces and tabs.
    mutating func skipSpacesAndTabs() {
        while " " == current || "\t" == current {
            advance()
        }
    }
    
    
    /// Moves past the rest of the current line, which includes a comment and the line break.
    mutating func skipRestOfLine() {
        while let scalar = current, "\n" != scalar {
            advance()
        }
        
        advance()
    }
    
    
    /// Reads a dotted key, e.g. `server.host` or `"quoted key".x`, and stops before the text after it.
    mutating func readKeyPath() -> [String] {
        var path: [String] = []
        
        while true {
            skipSpacesAndTabs()
            
            switch current {
            case "\"":
                path.append(readBasicString())
                
            case "'":
                path.append(readLiteralString())
                
            case .some(let scalar) where scalar.isBareKeyScalar:
                path.append(readBareKey())
                
            default:
                return path
            }
            
            skipSpacesAndTabs()
            
            if "." == current {
                advance()
            }
            else {
                return path
            }
        }
    }
    
    
    /// Reads a key that has only letters, digits, `-`, and `_`.
    mutating func readBareKey() -> String {
        var key = String.UnicodeScalarView()
        
        while let scalar = current, scalar.isBareKeyScalar {
            key.append(scalar)
            advance()
        }
        
        return String(key)
    }
    
    
    /// Reads a string in double quotes, and decodes its escapes. The current scalar must be the opening quote.
    mutating func readBasicString() -> String {
        var text = String.UnicodeScalarView()
        advance()
        
        while let scalar = current, "\"" != scalar, "\n" != scalar {
            advance()
            
            if "\\" == scalar, let escaped = current {
                text.append(contentsOf: readEscape(after: escaped).unicodeScalars)
            }
            else {
                text.append(scalar)
            }
        }
        
        advance()
        return String(text)
    }
    
    
    /// Reads a string in single quotes, which has no escapes. The current scalar must be the opening quote.
    mutating func readLiteralString() -> String {
        var text = String.UnicodeScalarView()
        advance()
        
        while let scalar = current, "'" != scalar, "\n" != scalar {
            text.append(scalar)
            advance()
        }
        
        advance()
        return String(text)
    }
    
    
    /// Reads the rest of an escape in a basic string, and gives the text that it means.
    ///
    /// - Parameter escaped: The scalar after the backslash, which is the current scalar
    mutating func readEscape(after escaped: Unicode.Scalar) -> String {
        advance()
        
        switch escaped {
        case "u", "U", "x":
            let length = ["u": 4, "U": 8, "x": 2][String(escaped)] ?? 0
            let hexadecimal = String(String.UnicodeScalarView(scalars[index...].prefix(length)))
            advance(by: length)
            return UInt32(hexadecimal, radix: 16)
                .flatMap { Unicode.Scalar($0) }
                .map { String($0) }
                ?? ""
            
        default:
            return ["n": "\n", "t": "\t", "r": "\r", "b": "\u{8}", "f": "\u{C}", "e": "\u{1B}"][String(escaped)]
                ?? String(escaped)
        }
    }
}



// MARK: - Skipping values

private extension TomlScanner {
    
    /// Moves past one value, which can use more than one line, e.g. an array or a multi-line string.
    mutating func skipValue() {
        skipSpacesAndTabs()
        
        if isAt("\"\"\"") || isAt("'''") {
            skipMultiLineString()
        }
        else if "\"" == current {
            _ = readBasicString()
        }
        else if "'" == current {
            _ = readLiteralString()
        }
        else if "[" == current || "{" == current {
            skipBrackets()
        }
        else {
            while let scalar = current, "\n" != scalar, "#" != scalar {
                advance()
            }
        }
    }
    
    
    /// Moves past a string with three quotes. The current scalars must be the opening quotes.
    mutating func skipMultiLineString() {
        let delimiter = isAt("\"\"\"") ? "\"\"\"" : "'''"
        let hasEscapes = "\"\"\"" == delimiter
        advance(by: 3)
        
        while nil != current, false == isAt(delimiter) {
            if hasEscapes, "\\" == current {
                advance()
            }
            
            advance()
        }
        
        advance(by: 3)
        
        // A multi-line string can end with up to two more quotes, which are part of its text.
        while let scalar = current, delimiter.unicodeScalars.first == scalar {
            advance()
        }
    }
    
    
    /// Moves past an array or an inline table, which can contain strings, comments, and more brackets.
    mutating func skipBrackets() {
        var depth = 0
        
        repeat {
            switch current {
            case "[", "{":
                depth += 1
                advance()
                
            case "]", "}":
                depth -= 1
                advance()
                
            case "\"", "'":
                if isAt("\"\"\"") || isAt("'''") {
                    skipMultiLineString()
                }
                else if "\"" == current {
                    _ = readBasicString()
                }
                else {
                    _ = readLiteralString()
                }
                
            case "#":
                while let scalar = current, "\n" != scalar {
                    advance()
                }
                
            default:
                advance()
            }
        } while 0 < depth && nil != current
    }
}



private extension Unicode.Scalar {
    
    /// Whether this scalar can be part of a bare key: an ASCII letter, a digit, `-`, or `_`.
    var isBareKeyScalar: Bool {
        switch self {
        case "A"..."Z", "a"..."z", "0"..."9", "-", "_":
            true
            
        default:
            false
        }
    }
}
