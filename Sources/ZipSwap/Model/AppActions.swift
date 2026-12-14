import AppKit
import Foundation

extension AppModel {
    /// Counts one Claude free reset as used, after it was claimed on claude.ai.
    func countClaudeResetUsed(_ account: Account, kind: ClaudeResetKind, openClaude: Bool) {
        if openClaude { NSWorkspace.shared.open(ClaudeService.usagePage) }
        guard claudeResets.use(kind, account.email) else { return }
        let left = claudeResets.usable(kind, for: account.email)
        show("\(account.title): one \(kind.title) reset counted, \(left) left")
        // The cleared limits show once claude-swap reads the account again.
        Task { try? await Task.sleep(for: .seconds(90)); await refreshClaude() }
    }

    func setCancelled(_ account: Account, _ cancelled: Bool) {
        accountMarks.setCancelled(account, cancelled)
    }

    func setPlanPrice(_ account: Account, cents: Int?) {
        accountMarks.setPrice(account, cents: cents)
    }

    func setPlanWorksUntil(_ account: Account, _ day: Date?) {
        accountMarks.setWorksUntil(account, day)
    }

    func setHidden(_ account: Account, _ hidden: Bool) {
        accountMarks.setHidden(account, hidden)
        if hidden && account.isActive { show("\(account.title) stays on the panel while it's in use") }
    }

    func showAllAccounts() {
        for account in hiddenAccounts { accountMarks.setHidden(account, false) }
    }

    func setClaudeResets(_ account: Account, left: Int, fable: Int, expires: Date?) {
        claudeResets.set(account.email, left: left, fable: fable, expires: expires)
    }

    func activate(_ account: Account) {
        if let reason = account.manualSwitchReason() { showError(reason); return }
        Task {
            do {
                try await performSwitch(account, reason: "manual")
                await refreshAll()
                flash(); show("Default \(account.provider.title) login: \(account.title)")
            } catch { showError(error.localizedDescription) }
        }
    }

    /// A success receipt is created only after identity readback in the default
    /// CLI scope. Existing Orca/terminal processes are never claimed as switched.
    /// `expectingActive` aborts the switch when another switch already moved
    /// the default login while this one waited for the engine to pause.
    func performSwitch(_ account: Account, reason: String, expectingActive: Account? = nil) async throws {
        let token = try coordinator.begin(account.provider, accountID: account.id)
        busy.insert(account.id)
        defer {
            busy.remove(account.id)
            coordinator.finish(token)
            if account.provider == .claude { applyClaudeAuto() }
        }
        Diagnostics.record(provider: account.provider, operation: "switch", accountID: account.id, outcome: "started")
        let fromName = activeAccount(for: account.provider)?.name ?? "none"
        do {
            if account.provider == .claude { try await engine.pause() }
            switch account.provider {
            case .claude:
                guard let slot = account.slot else { throw ShellError.failed("This Claude account has no valid slot.") }
                if let expected = expectingActive {
                    let current = try await ClaudeService.list().first(where: \.isActive)
                    guard current?.slot == expected.slot else {
                        throw ShellError.failed("The default Claude login already changed. Nothing was switched.")
                    }
                }
                try await ClaudeService.switchTo(slot: slot)
                lastClaudeSwitchAt = .now
                claude = claude.map { var value = $0; value.isActive = value.id == account.id; value.activeIdentityVerified = value.isActive; return value }
            case .codex:
                guard let target = storedAccount(for: account) else { throw ShellError.failed("This Codex account is no longer saved.") }
                let activeID = activeCodex?.providerAccountID
                let preflight = await CodexService.fetch(target, isActive: false)
                guard preflight.readingTrusted(at: .now), !preflight.isBlocked else {
                    throw ShellError.failed(preflight.problem ?? "The selected Codex account has no confirmed allowance.")
                }
                try CodexService.switchTo(target, expectedLiveID: activeID)
                try await CodexService.verifyDefaultIdentity(target.accountId)
                lastCodexAutoSwitch = .now
                codexCooldownUntil = ProcessInfo.processInfo.systemUptime + 300
                UserDefaults.standard.set(lastCodexAutoSwitch, forKey: "lastCodexVerifiedSwitch")
                codex = codex.map { var value = $0; value.isActive = value.id == account.id; value.activeIdentityVerified = value.isActive; return value }
            case .gemini:
                throw ShellError.failed("Gemini accounts are read-only in ZipSwap.")
            }
            coordinator.finish(token, verified: true)
            Diagnostics.record(provider: account.provider, operation: "switch", accountID: account.id, outcome: "verified")
            do { try SwitchJournal.append(provider: account.provider, from: fromName, to: account.name, reason: reason) }
            catch { showError("The account switched, but its history receipt could not be saved.") }
        } catch {
            Diagnostics.record(provider: account.provider, operation: "switch", accountID: account.id, outcome: "failed")
            // A concurrently changed external login is authoritative. Never
            // restore an older credential to conceal an ambiguous outcome.
            Task { await refreshAll() }
            throw error
        }
    }

    func rename(_ account: Account, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != account.name, trimmed.count <= 100 else { return }
        Task {
            do {
                let token = try coordinator.begin(account.provider, accountID: account.id)
                defer { coordinator.finish(token) }
                switch account.provider {
                case .claude:
                    guard let slot = account.slot else { return }
                    try await ClaudeService.rename(slot: slot, to: trimmed)
                    await refreshClaude()
                case .codex:
                    guard !trimmed.isEmpty, let index = stored.firstIndex(where: { "codex-\($0.id)" == account.id }) else { return }
                    let previous = stored
                    var next = stored; next[index].name = trimmed
                    try CodexService.saveIndex(next, replacing: previous)
                    stored = next
                    if let index = codex.firstIndex(where: { $0.id == account.id }) { codex[index].name = trimmed }
                case .gemini:
                    guard !trimmed.isEmpty else { return }
                    GeminiTokenStore.setCustomName(trimmed, for: account.id)
                    if let index = gemini.firstIndex(where: { $0.id == account.id }) { gemini[index].name = trimmed }
                }
            } catch { showError(error.localizedDescription) }
        }
    }

    func setInRotation(_ account: Account, _ enabled: Bool) {
        guard let slot = account.slot else { return }
        Task {
            do {
                let token = try coordinator.begin(.claude, accountID: account.id)
                defer { coordinator.finish(token) }
                try await ClaudeService.setInRotation(slot: slot, enabled)
                await refreshClaude()
            } catch { showError(error.localizedDescription) }
        }
    }

    func addClaudeLogin() {
        Task {
            do {
                let token = try coordinator.begin(.claude, accountID: "current")
                defer { coordinator.finish(token) }
                _ = try await ClaudeService.addCurrentLogin()
                show("Saved the current default Claude CLI login")
                await refreshClaude()
            } catch { showError(error.localizedDescription) }
        }
    }

    func addClaudeAccount() {
        guard loginTask == nil else { return }
        loginTask = Task {
            defer { loginTask = nil; applyClaudeAuto() }
            do {
                let token = try coordinator.begin(.claude, accountID: "new")
                defer { coordinator.finish(token) }
                try await engine.pause()
                show("Finish signing in to the new Claude account in your browser")
                let email = try await ClaudeLoginRepair.addNew()
                show("Added \(email)")
                await refreshClaude()
            } catch is CancellationError { show("Sign-in cancelled") }
            catch { showError(error.localizedDescription) }
        }
    }

    /// Signs a saved Claude account in again, which also moves its sign-in end.
    /// From the menu it opens the default browser. From an agent request
    /// (`zipswap://renew-login?email=`) the link goes to the agent's status file
    /// instead, and every step is written there for the agent to follow.
    func repairClaudeLogin(_ account: Account, forAgent: Bool = false) {
        guard account.provider == .claude, let slot = account.slot else { return }
        let report: (LoginRenewal.Status) -> Void = { status in
            guard forAgent else { return }
            try? LoginRenewal.write(status)
        }
        guard loginTask == nil, !coordinator.busy(.claude) else {
            report(LoginRenewal.status(account.email, .failed, message: "ZipSwap is busy with another sign-in or switch. Try again in a minute."))
            return
        }
        report(LoginRenewal.status(account.email, .starting))
        agentRenewalEmail = forAgent ? account.email : nil
        loginTask = Task {
            defer { loginTask = nil; agentRenewalEmail = nil }
            var linkWatch: Task<Void, Never>?
            defer { linkWatch?.cancel() }
            do {
                let token = try coordinator.begin(.claude, accountID: account.id)
                busy.insert(account.id)
                defer { busy.remove(account.id); coordinator.finish(token); applyClaudeAuto() }
                try await engine.pause()
                var browser: URL?
                var extra: [String: String] = [:]
                if forAgent {
                    guard let helper = OwnedProcess.bundleSupervisor, FileManager.default.isExecutableFile(atPath: helper.path) else {
                        throw ShellError.failed("ZipSwap's helper is missing. Reinstall ZipSwap.")
                    }
                    try? FileManager.default.removeItem(at: LoginRenewal.linkFile)
                    browser = helper
                    extra[LoginRenewal.linkFileVariable] = LoginRenewal.linkFile.path
                    linkWatch = Task {
                        guard let link = try? await LoginRenewal.awaitLink() else { return }
                        report(LoginRenewal.status(account.email, .openLink, signInURL: link))
                    }
                    show("An agent is renewing \(account.title)")
                } else {
                    show("Finish signing in to \(account.title) in your browser")
                }
                defer { try? FileManager.default.removeItem(at: LoginRenewal.linkFile) }
                try await ClaudeLoginRepair.repair(slot: slot, email: account.email, browser: browser, extraEnvironment: extra)
                linkWatch?.cancel()
                await refreshClaude()
                let ends = claude.first { $0.slot == slot }?.loginExpiresAt
                // Only a fresh sign-in moves the end date; an unchanged one means
                // the saved login was not replaced.
                if let before = account.loginExpiresAt, ends.map({ $0 <= before }) ?? true {
                    throw ShellError.failed("Signed in, but the saved login still ends \(Format.clock(before)). Choose Renew Sign-In to retry.")
                }
                report(LoginRenewal.status(account.email, .done, signInEnds: ends))
                show("\(account.title) signed in again")
            } catch is CancellationError {
                report(LoginRenewal.status(account.email, .failed, message: "Sign-in was cancelled."))
                show("Sign-in cancelled")
            } catch {
                report(LoginRenewal.status(account.email, .failed, message: ContextRedaction.clean(error.localizedDescription)))
                showError(error.localizedDescription)
            }
        }
    }

    /// An agent's `zipswap://renew-login?email=…&cancel=1`: stops that agent
    /// renewal, so a sign-in it can't finish doesn't hold auto-switch for ten minutes.
    func cancelAgentRenewal(email: String) {
        guard let current = agentRenewalEmail, current.caseInsensitiveCompare(email) == .orderedSame else { return }
        loginTask?.cancel()
    }

    /// An agent's `zipswap://renew-login?email=` request. Only a saved Claude
    /// account's email is accepted.
    func renewLoginForAgent(email: String) {
        Task {
            // A request can launch ZipSwap before its first account read.
            if claude.isEmpty { await refreshClaude() }
            guard let account = claude.first(where: { $0.email.caseInsensitiveCompare(email) == .orderedSame }) else {
                try? LoginRenewal.write(LoginRenewal.status(email, .failed, message: "No saved Claude account has this email."))
                return
            }
            repairClaudeLogin(account, forAgent: true)
        }
    }

    func addCodexAccount() {
        guard !addingCodex, loginTask == nil else { return }
        addingCodex = true
        show("Finish signing in to ChatGPT in your browser")
        loginTask = Task {
            defer { addingCodex = false; loginTask = nil }
            do {
                let token = try coordinator.begin(.codex, accountID: "new")
                defer { coordinator.finish(token) }
                let (account, isNew) = try await CodexService.addAccount(existing: stored)
                if isNew {
                    let previous = stored
                    var next = stored; next.append(account)
                    try CodexService.saveIndex(next, replacing: previous)
                    stored = next
                }
                show(isNew ? "Added \(account.name)" : "Saved login refreshed")
                await refreshCodex()
            } catch is CancellationError { show("Sign-in cancelled") }
            catch { showError(error.localizedDescription) }
        }
    }
    func cancelLogin() { loginTask?.cancel() }

    func removeCodex(_ account: Account) {
        do {
            guard !account.isActive, let target = storedAccount(for: account) else { throw ShellError.failed("Switch away from this account before removing it.") }
            let token = try coordinator.begin(.codex, accountID: account.id)
            defer { coordinator.finish(token) }
            try CodexService.remove(target)
            stored = try CodexService.loadIndex()
            codex.removeAll { $0.id == account.id }
        } catch { showError(error.localizedDescription); Task { await refreshCodex() } }
    }

    func useResetCredit(_ account: Account) {
        guard !busy.contains(account.id), !coordinator.busy(.codex), account.readingTrusted(at: .now),
              account.resetProblem == nil, let target = storedAccount(for: account),
              let creditID = account.pendingResetID ?? account.resetCredits.first?.id else { return }
        busy.insert(account.id)
        Task {
            defer { busy.remove(account.id) }
            do {
                let token = try coordinator.begin(.codex, accountID: account.id)
                defer { coordinator.finish(token) }
                let message = try await CodexService.useResetCredit(target, isActive: account.isActive, creditId: creditID)
                show(message)
                codexPoll[target.id] = nil
                await refreshCodex()
            } catch {
                showError(error.localizedDescription)
                codexPoll[target.id] = nil
                await refreshCodex()
            }
        }
    }

    func restoreCodexIndex() {
        do {
            let token = try coordinator.begin(.codex, accountID: "index")
            defer { coordinator.finish(token) }
            try CodexService.store.restoreIndexBackup()
            stored = try CodexService.loadIndex()
            codexError = nil
            Task { await refreshCodex() }
        } catch { showError(error.localizedDescription) }
    }

    func recoverSavedLogins() {
        do {
            let token = try coordinator.begin(.codex, accountID: "recovery")
            defer { coordinator.finish(token) }
            let count = try CodexService.store.recoverSavedLogins()
            stored = try CodexService.loadIndex()
            show("Recovered \(count) saved Codex logins")
            Task { await refreshCodex() }
        } catch { showError(error.localizedDescription) }
    }

    func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "ZipSwap-diagnostics.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try PrivateFile.write(try Diagnostics.supportData(), to: url); show("Diagnostics saved") }
        catch { showError(error.localizedDescription) }
    }

    func retireLegacyMenuBar() {
        Task {
            do {
                try await ClaudeService.retireLegacyMenuBar()
                legacyRunning = await ClaudeService.legacyMenuBarRunning()
                applyClaudeAuto()
                show("ZipSwap now runs auto-switch")
            } catch { showError(error.localizedDescription) }
        }
    }
    func storedAccount(for account: Account) -> CodexStoredAccount? { stored.first { "codex-\($0.id)" == account.id } }
}
