import Testing

import AutomailCore



/// Protects the promise of ``SecretFilter``: text with a usual sign of a secret does not go to Claude.
struct SecretFilterTests {
    
    /// The filter that all tests use.
    private let filter = SecretFilter()
    
    
    @Test(arguments: [
        "G-482913 is your Google verification code",
        "Your Uber code: 4821",
        "482913 is your Instagram code",
        "Your Slack confirmation code: ABC-DEF",
        "Your verification code is x7k9p2",
        "Your PIN is 0000",
        "Use 4 8 2 9 1 3 to log in",
        "Your one-time passcode: 48 29 13",
        "Sign-in code ４８２９１３",
        "인증번호 [482913]",
        "Tu código es 4821",
        "Microsoft account security code: 482913",
        "Your 2FA token: Q7Z-K2M",
    ])
    func loginCodesAreHidden(text: String) {
        #expect(.loginCode == filter.reasonToHide(text))
    }
    
    
    @Test(arguments: [
        "482913",
        "4821",
        "482 913",
        "482-913",
        "🔐 482913 🔐",
        "X7K9P2",
        "(x7k9p2)",
    ])
    func loneCodesAreHidden(text: String) {
        #expect(.loginCode == filter.reasonToHide(text))
    }
    
    
    @Test(arguments: [
        "Reset: aGVsbG8gd29ybGQ1234567",
        "Session 8f14e45fceea167a5a36dedd4bea2543",
        "UPS: package 1Z999AA10123456784",
    ])
    func longTokensAreHidden(text: String) {
        #expect(.secretToken == filter.reasonToHide(text))
    }
    
    
    @Test(arguments: [
        "Reset your password: https://example.com/r?t=4f7k",
        "Visit www.example.com now",
        "HTTP://EXAMPLE.COM",
    ])
    func linksAreHidden(text: String) {
        #expect(.link == filter.reasonToHide(text))
    }
    
    
    @Test(arguments: [
        "Robot camo is back",
        "Your order #1234567 has shipped",
        "50% off everything this weekend",
        "Reset your password",
        "Verify your email address",
        "New sign-in to your account",
        "URGENT: Verify your account",
        "Login attempt from iPhone 15 Pro",
        "Your 2FA code",
        "Invoice INV-2026-000123 from Acme",
        "Your receipt from Apple. #MB12345678",
        "Meeting at 10:30 on 12/08",
        "Re: lunch?",
        "",
        "안녕하세요",
    ])
    func ordinaryTextIsNotHidden(text: String) {
        #expect(nil == filter.reasonToHide(text))
    }
    
    
    @Test
    func reasonsHaveTheTextOfTheBatchFormat() {
        #expect(["login-code", "secret-token", "link", "undecodable"] == HiddenReason.allCases.map(\.rawValue))
    }
}
