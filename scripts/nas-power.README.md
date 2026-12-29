# NAS Power Management

The Synology DS412+ can be started, shut down, and checked remotely using GitHub Actions and the self-hosted runner on the Ubuntu home-server. The NAS does not need to expose its SSH or Wake-on-LAN ports to the internet.

## How it works

```text
GitHub Actions → Ubuntu home-server → Synology NAS (192.168.0.186)
                                     ├── Wake-on-LAN (start)
                                     ├── Restricted SSH (shutdown)
                                     └── Network/DSM checks (status)
```

## NAS configuration

- Enabled Wake-on-LAN for LAN 1 and verified that Ubuntu could start the NAS using its MAC address.
- Enabled SSH and created a dedicated DSM administrator account, `nas-power`. This is separate from the existing Home Server storage account.
- Enabled user home service and ensured the automation account could access its home directory.
- Created `/etc/sudoers.d/nas-power` because DSM does not provide `visudo`. The file is owned by root with permissions `440` and contains:

  ```text
  nas-power ALL=(root) NOPASSWD: /usr/syno/sbin/synopoweroff ""
  ```

  This permits passwordless execution of the Synology shutdown utility without additional arguments, rather than unrestricted passwordless sudo.
- Created the root-owned executable `/usr/local/sbin/nas-power-ssh`, which accepts only two SSH commands: `check` (tests authentication) and `shutdown` (runs the graceful shutdown utility). Other commands are rejected.

## SSH authentication

A dedicated, passphrase-free RSA key was generated on Ubuntu for unattended automation:

- Private key: `~/.ssh/nas_power` (kept on Ubuntu)
- Public key: `~/.ssh/nas_power.pub`
- NAS authorized keys: `/var/services/homes/nas-power/.ssh/authorized_keys`

The public key entry restricts connections to Ubuntu's LAN IP address, forces execution of the command handler, and disables interactive terminals and SSH forwarding. The automation does not need a NAS password or unrestricted administrative SSH access. The DSM account itself remains an administrator.

## Repository files

| File | Purpose |
| --- | --- |
| `.github/workflows/nas-power.yml` | Defines the manual GitHub Actions workflow, runner labels, environment variables, and concurrency limits. Checks out the repository and invokes the Bash script. |
| `scripts/nas-power.sh` | Implements Wake-on-LAN, restricted SSH shutdown, DSM/network status checks, and operation verification. |

The workflow uses the runner labels `self-hosted`, `Linux`, `X64`, and `home-server`. The NAS MAC address is configured as the repository Actions variable `NAS_MAC`. The broadcast address is `192.168.0.255`.

## Usage

In the Home-Server repository, open **Actions → NAS Power Management → Run workflow**, and select:

- `start`: Send a Wake-on-LAN packet and wait for DSM to become reachable.
- `shutdown`: Authenticate through SSH, request a graceful shutdown, and wait for the NAS to become unreachable.
- `status`: Check whether the NAS and DSM are reachable without changing their power state.

The underlying SSH authentication, command restrictions, remote graceful shutdown, and Wake-on-LAN startup were successfully tested manually from Ubuntu. The separated GitHub workflow still needs an end-to-end test; network unreachability alone does not prove that the NAS is physically powered off.

## Maintenance

- Never commit the private SSH key or NAS passwords. Only trusted workflows should run on the self-hosted runner.
- Keep Ubuntu's LAN IP stable so the SSH source restriction continues to work.
- After a DSM update or NAS reinstall, recheck the sudoers rule, command handler, authorized key, and SSH host fingerprint.
- Wake-on-LAN requires continuous power and may not work after an improper shutdown. It is not a substitute for power recovery or diagnosing hardware failures.
