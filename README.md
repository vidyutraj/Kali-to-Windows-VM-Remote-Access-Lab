# Kali to Windows VM: SSH Authentication Lab (Password and Key-Based)

This document is a detailed write-up of a hands-on lab where I set up **SSH access from a Kali Linux VM into a Windows Pro VM**, first using **password-based authentication**, and then hardening it using **public/private key authentication** for automatic, passwordless login.

My goal of this lab was to understand:

* How SSH authentication actually works
* How Windows OpenSSH differs from Linux/macOS
* Where things break in real systems and how to debug them

---

## Lab Overview

**Client (attacker / admin machine)**

* Kali Linux VM
* OpenSSH client

**Target machine**

* Windows Pro VM
* Local user account: `USER`
* Account is a member of the **Administrators** group

**Network**

* Both VMs on the same virtual network
* Private RFC1918 IP addressing (using reserved IP address ranges for internal networks)

---

## Phase 0 — Network Verification

Before touching SSH, I verified basic connectivity.

### On Windows

```cmd
ipconfig
```

This gave me the correct IP address of the Windows VM.

### On Kali

```bash
ping <windows-ip>
```

**Lesson:** One thing I encountered with this lab was that VM IPs can change between reboots. Always confirm IP before debugging authentication.

---

## Phase 1 — Installing OpenSSH Server on Windows

### Initial Attempt (Failed)

I first attempted to install OpenSSH via Windows Optional Features using PowerShell:

```powershell
Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0
```

This failed with:

```
Error code = 0x800f0950
```

**Meaning:** Windows Update / optional feature installation was blocked. This is common in VMs and enterprise environments.

---

### Manual Installation (Successful)

I manually installed OpenSSH using Microsoft’s official GitHub release:

* Repository: `PowerShell/Win32-OpenSSH`
* Downloaded: `OpenSSH-Win64.zip`

Extracted to:

```
C:\Program Files\OpenSSH
```

Then installed the services:

```powershell
cd "C:\Program Files\OpenSSH"
.\install-sshd.ps1
```

Successful output confirmed:

```
sshd and ssh-agent services successfully installed
```

---

## Phase 2 — Starting SSH and Enabling Access

### Start and Enable SSHD

```powershell
Start-Service sshd
Set-Service sshd -StartupType Automatic
```

### Open Firewall Port 22

```powershell
New-NetFirewallRule -Name sshd -DisplayName "OpenSSH Server" \
  -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22
```

### Verify SSH is Listening

```powershell
netstat -an | findstr :22
```

Expected output:

```
0.0.0.0:22   LISTENING
```

---

## Phase 3 — SSH Password-Based Authentication

Before touching keys, I validated **basic SSH password login**.

### On Windows

Because the VM auto-logged me in, I explicitly set a password for the local user:

```cmd
net user USER *
```

(This required an **Administrator** command prompt.)

---

### From Kali

```bash
ssh USER@<windows-ip>
```

Results:

* Host key prompt → accepted
* Windows account password prompt → entered
* SSH login succeeded

**This step was critical**: it confirmed that

* Networking worked
* SSHD worked
* Credentials were valid

Only after this baseline worked did I move on to using a hardened keys method.

---

## Phase 4 — Generating an SSH Key Pair (Kali)

On Kali:

```bash
ssh-keygen -t ed25519 -C "kali-to-windows-lab"
```

This created:

* **Private key:** `~/.ssh/id_ed25519`
* **Public key:** `~/.ssh/id_ed25519.pub`

The public key was displayed using:

```bash
cat ~/.ssh/id_ed25519.pub
```

---

## Phase 5 — Where Windows Looks for SSH Keys (Critical Insight)

This was the **most important learning point of the lab**.

Because the Windows account `USER` is a member of the **Administrators** group, Windows OpenSSH does **NOT** use:

```
C:\Users\User\.ssh\authorized_keys
```

Instead, it uses:

```
C:\ProgramData\ssh\administrators_authorized_keys
```

This behavior is **Windows-specific** and differs from Linux/macOS.

---

## Phase 6 — Creating the Admin Authorized Keys File (Correctly)

### Avoiding Notepad Pitfalls

Notepad frequently:

* Appends `.txt`
* Uses UTF-16 / BOM encoding

Both cause SSH to silently reject keys.

### Correct Method (PowerShell)

From **Admin PowerShell**:

```powershell
"ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJMAlDTSAYnFXGBLq5VhjLq4tZSo3X6rbhD0zhqw5c/Y kali-to-windows-lab" |
Out-File -Encoding ascii C:\ProgramData\ssh\administrators_authorized_keys
```

Verify contents:

```powershell
type C:\ProgramData\ssh\administrators_authorized_keys
```

---

## Phase 7 — Fixing Windows ACLs (Mandatory)

Windows OpenSSH enforces strict permissions.

```powershell
icacls C:\ProgramData\ssh\administrators_authorized_keys /inheritance:r
icacls C:\ProgramData\ssh\administrators_authorized_keys /grant "Administrators:R"
```

Verify:

```powershell
icacls C:\ProgramData\ssh\administrators_authorized_keys
```

Expected:

```
Administrators:(R)
```

---

## Phase 8 — Restart SSHD

```powershell
Restart-Service sshd
```

---

## Phase 9 — SSH Key-Based Login (Passwordless)

From Kali:

```bash
ssh USER@<windows-ip>
```

Result:

* No Windows password prompt
* Optional key passphrase prompt (I configured it as a fall-back option)
* Immediate login

### Verification with Debug Output

```bash
ssh -v USER@<windows-ip>
```

Key success line:

```
Authentication succeeded (publickey).
```

---

## Key Lessons Learned

1. **Always validate password-based SSH first**
2. **Windows OpenSSH behaves differently for admin users**
3. **File extensions silently break SSH on Windows**
5. **ACLs are enforced strictly and fail silently**
6. **SSH debug output is the single best troubleshooting tool**

---

## Security Takeaways

* Password auth is useful for validation, but weak long-term
* Key-based SSH is:

  * Stronger
  * Resistant to brute force
  * Standard in enterprise and cloud environments
* Windows can be hardened to Linux-level SSH security

---

## Extensions of This Lab (Next Steps)

* Disable password authentication in `sshd_config`
* Add SSH logging + monitoring
* Build detection rules for failed SSH attempts

---

**End of lab.**
