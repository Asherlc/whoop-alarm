import SwiftUI

/// Compact native sign-in sheet for Dofek account.
/// Provides email/password fields, loading/error states, and a disconnect control when signed in.
struct DofekAccountSheet: View {
    @Environment(DofekAccount.self) private var account
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var password = ""
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case email
        case password
    }

    var body: some View {
        NavigationStack {
            Form {
                if account.isSignedIn {
                    signedInContent
                } else {
                    signInContent
                }

                Section {
                    Link(
                        "Privacy Policy",
                        destination: URL(string: "https://github.com/Asherlc/whoop-alarm/blob/main/PRIVACY.md")!
                    )
                }
            }
            .navigationTitle(Text(account.isSignedIn ? "Dofek Account" : "Sign In to Dofek"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .disabled(account.isLoading)
                }
            }
            .interactiveDismissDisabled(account.isLoading)
            .disabled(account.isLoading)
            .onChange(of: account.isSignedIn) { _, signedIn in
                if signedIn {
                    email = ""
                    password = ""
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder
    private var signInContent: some View {
        Section {
            TextField("Email", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($focusedField, equals: .email)
                .onSubmit { focusedField = .password }

            SecureField("Password", text: $password)
                .textContentType(.password)
                .submitLabel(.go)
                .focused($focusedField, equals: .password)
                .onSubmit { signIn() }
        }

        if let error = account.errorMessage {
            Section {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }

        Section {
            Button(action: signIn) {
                if account.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    Text("Sign In")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(account.isLoading || email.isEmpty || password.isEmpty)
        }
    }

    @ViewBuilder
    private var signedInContent: some View {
        Section {
            Label("Signed in", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        }

        if let error = account.errorMessage {
            Section {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }

        Section {
            Button(role: .destructive) {
                Task { await account.signOut() }
            } label: {
                if account.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    Text("Disconnect")
                        .frame(maxWidth: .infinity)
                }
            }
            .disabled(account.isLoading)
        }
    }

    private func signIn() {
        guard !account.isLoading, !email.isEmpty, !password.isEmpty else { return }
        let submittedEmail = email
        let submittedPassword = password
        Task {
            await account.signIn(email: submittedEmail, password: submittedPassword)
            password = ""
        }
    }
}
