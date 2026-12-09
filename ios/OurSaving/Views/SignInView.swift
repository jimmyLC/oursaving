import SwiftUI

/// Email 驗證碼登入（免費開發者帳號不能用 Sign in with Apple；加入付費計畫後可再換回）
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var email = ""
    @State private var code = ""
    @State private var name = ""
    @State private var codeSent = false
    @FocusState private var focus: Field?

    private enum Field { case email, code, name }

    private var emailValid: Bool {
        let e = email.trimmingCharacters(in: .whitespaces)
        return e.contains("@") && e.contains(".") && e.count >= 5
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                BrandHero()
                    .padding(.top, 56)
                    .padding(.bottom, 40)

                VStack(alignment: .leading, spacing: 12) {
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .email)
                        .disabled(codeSent)
                        .brandField()

                    if codeSent {
                        Text("驗證碼已寄到 \(email)，10 分鐘內有效。").font(.caption).foregroundStyle(Color.cocoaSoft)
                        TextField("6 位數驗證碼", text: $code)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .font(.figure(22))
                            .focused($focus, equals: .code)
                            .onChange(of: code) { _, v in
                                let digits = String(v.filter(\.isASCII).filter(\.isNumber).prefix(6))
                                if digits != v { code = digits }
                            }
                            .brandField()
                        TextField("你的名字（另一半會看到，可不填）", text: $name)
                            .focused($focus, equals: .name)
                            .brandField()
                    }

                    Button(codeSent ? "一起開始" : "寄驗證碼") { Task { await submit() } }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(model.busy || (codeSent ? code.count != 6 : !emailValid))
                        .padding(.top, 4)

                    if codeSent {
                        HStack {
                            Button("改用其他 Email") { codeSent = false; code = "" }
                            Spacer()
                            Button("重新寄送") { Task { _ = await model.requestEmailCode(email) } }
                        }
                        .font(.footnote)
                        .foregroundStyle(Color.terracotta)
                        .disabled(model.busy)
                    }
                }

                #if DEBUG
                // 只在 Debug 版、且後端開了 DEV_MODE 時有效
                HStack {
                    Button("測試登入：Alice") { Task { await model.signIn(identityToken: "dev:alice", name: "Alice") } }
                    Button("測試登入：Bob") { Task { await model.signIn(identityToken: "dev:bob", name: "Bob") } }
                }
                .buttonStyle(.bordered)
                .font(.footnote)
                .padding(.top, 20)
                #endif

                Text("我們只用 Email 寄登入驗證碼，不會寄其他東西。")
                    .font(.caption)
                    .foregroundStyle(Color.cocoaSoft)
                    .multilineTextAlignment(.center)
                    .padding(.top, 20)
            }
            .padding(.horizontal, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .brandScreen()
    }

    private func submit() async {
        if !codeSent {
            if await model.requestEmailCode(email) {
                codeSent = true
                #if DEBUG
                if let dev = model.lastDevCode { code = dev } // 本機後端 DEV_MODE 才會回傳
                #endif
                focus = .code
            }
        } else {
            await model.verifyEmailCode(email: email, code: code, name: name)
        }
    }
}

/// 品牌主視覺：新芽、gather.、標語
struct BrandHero: View {
    var body: some View {
        VStack(spacing: 10) {
            BrandMark().frame(width: 120)
            Wordmark(size: 52)
            Text("Grow your future, together.")
                .font(.system(size: 14, weight: .medium, design: .serif))
                .tracking(2)
                .foregroundStyle(Color.cocoa)
            Text("— 一點一滴，共築未來。 —")
                .font(.footnote)
                .tracking(3)
                .foregroundStyle(Color.cocoaSoft)
        }
    }
}
