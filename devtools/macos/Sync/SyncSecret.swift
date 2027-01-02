import Foundation

/// A password typed inside a command. SecretScan knows keys by their shape; a password has none, so this goes by the place it
/// stands in. When in doubt it is one: a command held back costs little, a password sent cannot be taken back. No such list is
/// ever complete, so the page says "looks like" and no more. TermSecret (Term/TermWatch.swift) is asked as well.
enum SyncSecret {
    /// What stands there is not the secret itself: a variable, a file, a word to fill in.
    private static let open = #"(?!["']?(?:\$|<|\{\{|@|%[A-Z_]+%))"#
    private static let word = #"(?:pass(?:word|wd|phrase|code)?|pwd|pw|secret|token|credentials?|api[-_]?key|access[-_]?key|private[-_]?key|secret[-_]?key|auth[-_]?(?:key|token)|client[-_]?secret|requirepass|masterauth|psk|pin|otp|mk|mật\s*(?:khẩu|mã)|mat[\s_-]?khau)"#
    private static let grown = #"(?:pass(?:word|wd|phrase|code|in|out)?|pwd|pw|secret|token)"#
    private static let all: [NSRegularExpression] = [
        // --password x, --db-password=x, -passwd x, -token x
        #"(?:^|\s)--?(?:[a-z0-9]+[-_.])*"# + word + #"(?:[-_][a-z0-9]+)*(?:\s*=\s*|\s+)"# + open + #"["']?[^\s"'-]"#,
        // DB_PASSWORD=x, password: x, "token":"x", ?api_key=x
        #"(?:^|[^a-z0-9$])(?:[a-z0-9]+[-_.])*"# + word + #"(?:[-_][a-z0-9]+)*["']?\s*[=:]\s*"# + open + #"["']?[^\s"'&;|)]"#,
        #"[a-z0-9]"# + #"(?:password|passwd|secret|token|apikey)["']?\s*[=:]\s*"# + open + #"["']?[^\s"'&;|)]"#,
        // https://me:x@host
        #"[a-z][a-z0-9+.-]*://[^\s/:@]*:"# + open + #"[^\s/@]+@"#,
        // The same without a scheme: //me:x@host, me:x@host. An image's digest is none.
        #"(?:^|[\s"'=])//[^\s/:@]+:"# + open + #"[^\s@]+@"#, #"(?:^|[\s"'=])[^\s/:@"'=]+:"# + open + #"[^\s/@]+@(?!sha\d+:)[^\s]"#,
        // The word grown together with another one: -storepass x, -srckeypass x, -Dkeypass=x, STOREPASS=x. Not "bypass".
        #"(?:^|\s)--?[a-z0-9_.-]*(?<!by)"# + grown + #"(?:\s*=\s*|\s+)"# + open + #"["']?[^\s"'-]"#,
        #"[a-z0-9](?<!by)(?<!com)(?:pass|passphrase|passcode|pwd)["']?\s*=\s*"# + open + #"["']?[^\s"'&;|)/]"#,
        #"\b(?:keytool|jarsigner)\b[^|;&]*\s-new\s+"# + open + #"["']?[^\s"'-]"#,
        // curl -u me:x, -ume:x, --user me:x
        #"(?:^|\s)(?:-[a-z]*u|--(?:proxy-)?user)[\s=]*["']?(?!\d+:\d+(?:\s|$))[^\s:"'$]+:"# + open + #"[^\s:/]"#,
        #"authorization\s*:\s*(?:basic|bearer|token|apikey)?\s*"# + open + #"\S{4}"#,
        // mysql -px, sshpass -p x, docker login -p x, redis-cli -a x, smbclient -U me%x
        #"\b(?:mysql\w*|mariadb[\w-]*|mycli|7z\w*|unrar|rar)\b[^|;&]*\s-p"# + open + #"["']?[^\s"']"#,
        #"\bsshpass\b[^|;&]*\s-p\s*"# + open + #"\S"#,
        #"\b(?:login|zip|unzip|sqlcmd|bcp|ldap\w+|mongo\w*|openssl|htpasswd|ipmitool|cqlsh|influx|vncviewer|xfreerdp|rdesktop)\b[^|;&]*\s[-/](?:p|P|w)[\s:]*"# + open + #"["']?[^\s"'-]"#,
        #"\bredis-cli\b[^|;&]*\s-a\s*"# + open + #"\S"#,
        #"\s-U\s*[^\s%]+%"# + open + #"\S"#,
        #"\b(?:htpasswd|openssl)\b[^|;&]*\s(?:-[a-z]*b[a-z]*|-k|-pass(?:in|out)?)\s+"# + open + #"(?!file:|env:|stdin)\S"#,
        // echo x | sudo -S, | passwd --stdin
        #"(?:echo|printf|<<<)[^|]*(?:\|\s*(?:sudo\s[^|]*-\w*S|passwd|docker\s+login|su\b))"#, #"\bsudo\s[^|]*-\w*S[^|]*<<<"#,
        #"\bidentified\s+(?:\w+\s+\w+\s+)?by\s+["']"#, #"\bpassword\s+["'][^"']"#,
        #"\bsecurity\s+(?:add-\w+-password|unlock-keychain)\b[^|;&]*\s-[wp]\s*"# + open + #"\S"#,
        // A name that ends in KEY and is given a value: SSH_KEY=x. A file is none.
        #"(?-i:(?:^|[^A-Za-z0-9$])[A-Z0-9_]*KEY)=(?!["']?[~/.])"# + open + #"["']?[^\s"']"#,
        // In an address: ?key=x, &sig=x, a name or token before the @, a web hook
        #"[?&#;](?:[a-z0-9]+[-_.])*(?:key|sig|signature|auth|code|sid|sess|session(?:[-_]?id)?|access|jwt|credential|ticket|hash)=[^\s&"']*"#,
        #"[a-z][a-z0-9+.-]*://"# + open + #"[^\s/:@]{16,}@"#, #"/(?:web)?hooks?/(?:\S*/)?[a-z0-9_-]{8,}"#, #"/bot\d+:\S"#,
        // Cookies and headers that say who you are
        #"\bcookie["']?\s*[:=]\s*["']?[^\s=;"']+="# + open + #"[^\s;"']"#,
        #"(?:^|\s)(?-i:-[a-zA-Z]*b|--cookie)[\s=]*["']?[^\s=;"'/$-][^\s=;"'/]*="# + open + #"[^\s;"']"#,
        #"(?:-H|--header)[\s=]*["']?[a-z0-9-]*(?:auth|key|token|secret|session|csrf|signature)[a-z0-9-]*\s*:\s*"# + open + #"[^\s"']"#,
        // Handed to something that asks for one: tool <<< x, echo x | tool
        #"(?:"# + asks + #")[^|;&]*<<<\s*"# + open + #"["']?[^\s"']"#,
        #"\b(?:echo|printf)\s+(?:-\w+\s+|["']%s[^"']*["']\s+)*"# + open + #"["']?[^\s"'|][^|]*\|[^|]*(?:"# + asks + #")"#,
        #"\bexpect\b.*\bsend\s+(?:--?\w*\s+)*\\?["'{]?"# + open + #"[^\s"'\\]"#, #"\bkeystroke\s+\\?["'][^"']"#,
        // -N x and -P x where a tool takes one there; and beside a user's name, whatever the tool is. A number is a port.
        #"\bssh-keygen\b[^|;&]*\s(?-i:-[NP])\s*"# + open + #"(?:["'][^"']|[^\s"'-])"#,
        #"\b(?:mosquitto\w*|pdf\w+|unzip|zip|ipmitool|sqlcmd|bcp|psexec|influx|useradd|usermod|cypher-shell|kinit|lftp|ncftp\w*|curlftpfs)\b[^|;&]*\s(?-i:-[Pp])\s*"# + open + #"(?!\d+(?:\s|$))["']?[^\s"'-]"#,
        #"^(?!.*\b(?:mysql|mariadb))(?=.*\s(?-i:-[uU]|--user(?:name)?)[\s=]).*\s(?-i:-[PpwW])\s+"# + open + #"(?!["']?[\d.:]+(?:/\w+)?["']?(?:\s|$))["']?[^\s"'-]"#,
        #"\bsnmp\w+\b.*\s(?-i:-[cAX])\s*"# + open + #"[^\s-]"#, #"\blftp\b.*\s-u\s*[^\s,]+,"# + open + #"\S"#, #"\s-[uo]pw\s+"# + open + #"\S"#,
        // Where it comes by its place alone
        #"\bnet1?(?:\.exe)?\s+use\b.*\\\\\S+\s+(?![/*])"# + open + #"\S"#, #"\bnet1?(?:\.exe)?\s+use\b.*/user:\S+\s+(?![/*])"# + open + #"\S"#,
        #"\bnet1?(?:\.exe)?\s+user\s+[^\s/]+\s+(?![/*])"# + open + #"\S"#,
        #"-setairportnetwork\s+\S+\s+(?:"[^"]*"|'[^']*'|\S+)\s+"# + open + #"\S"#, #"\bwpa_passphrase\s+(?:"[^"]*"|'[^']*'|\S+)\s+"# + open + #"\S"#,
        #"\bbw\s+(?:unlock|login\s+\S+)\s+(?!-)"# + open + #"\S"#, #"\bredis-cli\b.*\sauth\s+"# + open + #"\S"#,
        #"\b(?:sqlplus|sqlldr|expdp|impdp|rman)\b.*\s[^\s/]+/"# + open + #"[^\s@/]+"#, #"\bqpdf\b.*--encrypt\s+"# + open + #"[^\s-]"#,
        // config set some_secret x, secret set NAME --body x, password x
        #"\b(?:config\w*|set|setx|put|add|write|login)\b[^|;&]*\s(?:\S*[-_.:/])?"# + word + #"(?:[-_][a-z0-9]+)*\s+"# + open + #"["']?[^\s"'|;&<>-]"#,
        #"\bsecrets?\b.*\s(?:-b|--body|--value|--data|--secret-string|--from-literal)(?:\s+|=)"# + open + #"["']?[^\s"'-]"#,
        #"^(?!.*\b(?:grep|rg|ag|ack|man|which)\b).*\s(?:password|passphrase|psk)\s+"# + open + #"["']?[^\s"'|;&<>-]"#,
        // A note behind the command: # mk: x, # pass x
        #"(?:^|\s)#.*(?<![\p{L}\p{N}])(?:"# + word + #"|login|đăng nhập)(?![\p{L}\p{N}])\s*(?:[:=]|là\s|is\s)?\s*[^\s:=]"#, #"(?:^|\s)#.*(?<![\p{L}\p{N}])(?:key|khoá|khóa)\s*[:=]\s*\S"#,
    ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }
    /// Programs and options that read a password from what they are handed.
    private static let asks = #"\blogin\b|passw|passphrase|secret|token|--stdin|stdinpass|-stdin\b|\bsudo\b|\bsu\b|\bunlock|\bssh(?:-add|-keygen|pass)?\s|\bgpg2?\b|\bopenssl\b|\bcryptsetup\b|\bsecurity\b|\bchpasswd\b|\bkinit\b|\bbw\b|\bop\b|\bvault\b|\bhdiutil\b|\bldap|\bsmbclient\b|\bmount"#

    /// In a name, a note, a group: people write "mk abc123" there without a sign before it. "Reset a password" is no password.
    private static let notes: [NSRegularExpression] = [
        #"(?<![\p{L}\p{N}])"# + word + #"(?![\p{L}\p{N}])\s*(?:[:=]|\(|là\s|is\s)\s*[^\s)]"#,
        #"(?<![\p{L}\p{N}])(?:pass|pw|pwd|mk|pin|otp)\s+\S"#,
        #"(?<![\p{L}\p{N}])"# + word + #"(?![\p{L}\p{N}])(?:\s+\S+){0,2}\s+(?=\S*\d)\S{4,}"#,
        #"^[^\s/:@]+:[^\s/@]+@\S"#, #"^[^\s/@]+/\S*\d\S*$"#,   // me:x@host, me/x1
    ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }

    /// In a character's instructions: prose, which speaks of passwords without giving one. So only a value that looks like one.
    private static let prose: [NSRegularExpression] = [
        #"(?<![\p{L}\p{N}])"# + word + #"(?![\p{L}\p{N}])\s*(?:[:=]|là\s|is\s)\s*"# + open + #"["']?\S+\s*$"#,
        #"(?<![\p{L}\p{N}])"# + word + #"(?![\p{L}\p{N}])\s*(?:[:=]|là\s|is\s)?(?:\s*\S+){0,2}\s+(?=\S*\d)\S{4,}"#,
        #"[a-z][a-z0-9+.-]*://[^\s/:@]*:"# + open + #"[^\s/@]+@"#,
    ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }

    private static func any(_ rules: [NSRegularExpression], _ text: String) -> Bool {
        let t = text.precomposedStringWithCanonicalMapping   // ậ may be written as three characters
        return t.split(whereSeparator: \.isNewline).contains { l in
            let s = String(l), r = NSRange(s.startIndex..., in: s)
            return rules.contains { $0.firstMatch(in: s, range: r) != nil }
        }
    }
    static func inside(_ text: String) -> Bool { any(all, text) }
    static func inWords(_ text: String) -> Bool { any(all, text) || any(notes, text) }
    static func inProse(_ text: String) -> Bool { any(prose, text) }
    /// `-u 1000:1000` is a user and a group by number, which TermSecret takes for a name and a password.
    static func numberless(_ text: String) -> String { text.replacingOccurrences(of: #"(\s)(?:-u|--user)[\s=]*\d+:\d+(?=\s|$)"#, with: "$1", options: .regularExpression) }
}
