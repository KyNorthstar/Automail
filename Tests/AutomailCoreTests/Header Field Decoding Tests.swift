import Testing

import AutomailCore



/// Protects the promise of ``String/init(headerField:)``: it decodes all of the text, or it gives `nil`.
struct HeaderFieldDecodingTests {
    
    @Test(arguments: [
        ("Robot camo is back", "Robot camo is back"),
        ("Café 안녕 👩‍💻", "Café 안녕 👩‍💻"),
        ("", ""),
        ("=?UTF-8?B?7JWI64WV?=", "안녕"),
        ("=?utf-8?b?7JWI64WV?=", "안녕"),
        ("=?UTF-8?Q?Caf=C3=A9_au_lait?=", "Café au lait"),
        ("=?utf-8?q?caf=c3=a9?=", "café"),
        ("Re: =?UTF-8?Q?caf=C3=A9?= is open", "Re: café is open"),
        ("=?UTF-8?Q?a?= =?UTF-8?Q?b?=", "ab"),
        ("=?UTF-8?Q?a?=\r\n\t=?UTF-8?Q?b?=", "ab"),
        ("=?UTF-8?Q?a?= x =?UTF-8?Q?b?=", "a x b"),
        ("=?UTF-8?B?SGk?=", "Hi"),
        ("=?UTF-8?B?SGk=?=", "Hi"),
        ("=?UTF-8?B??=", ""),
        ("=?UTF-8*en?Q?Hi?=", "Hi"),
        ("=?US-ASCII?Q?caf=C3=A9?=", "café"),
        ("=?ISO-8859-1?Q?Caf=E9?=", "Café"),
        ("=?iso-8859-15?Q?=A4_=BC?=", "€ Œ"),
        ("=?windows-1252?Q?=80_=93hi=94?=", "€ “hi”"),
        ("=?windows-1252?Q?=81?=", "\u{81}"),
        ("a =? b ?= c", "a =? b ?= c"),
        ("=?UTF-8?X?abc?=", "=?UTF-8?X?abc?="),
        ("100% =?", "100% =?"),
        ("=?=?UTF-8?Q?x?=", "=?x"),
    ])
    func decodesText(field: String, expected: String) {
        #expect(expected == String(headerField: Array(field.utf8)))
    }
    
    
    @Test(arguments: [
        [0x63, 0x61, 0x66, 0xE9],
        Array("=?EUC-KR?B?vsiz5w==?=".utf8),
        Array("=?UTF-8?B?!!!!?=".utf8),
        Array("=?UTF-8?B?S?=".utf8),
        Array("=?UTF-8?Q?=ZZ?=".utf8),
        Array("=?UTF-8?Q?=4?=".utf8),
        Array("=?UTF-8?B?w6g=?= and =?UTF-8?B?/w==?=".utf8),
        Array("=?UTF-8?Q?=C3?=".utf8),
    ] as [[UInt8]])
    func undecodableFieldGivesNil(field: [UInt8]) {
        #expect(nil == String(headerField: field))
    }
}
