# Role: users

Creates and removes Linux users, their groups, SSH authorized keys and sudo rights.
Users get **no password** from this role: access is by SSH key only.

## What it does

- Creates every group listed in `users_groups` and in the users' `groups`.
- Creates / removes users (`state: present | absent`), appending supplementary groups.
- Writes `~/.ssh/authorized_keys` (exclusive by default: unlisted keys are removed).
- Adds a validated (`visudo -cf`) drop-in `/etc/sudoers.d/90-ansible-<user>` for `sudo: true` users
  and removes it otherwise. Dots in names become `_` (sudo ignores files with a dot).

## Variables

| Variable | Default | Description |
|---|---|---|
| `users_list` | `[]` | Users: `name`, `comment`, `uid`, `shell`, `groups`, `sudo`, `ssh_keys`, `state` |
| `users_groups` | `[]` | Extra groups to create |
| `users_default_shell` | `/bin/bash` | Shell when a user sets none |
| `users_sudo_nopasswd` | `true` | Passwordless sudo |
| `users_exclusive_ssh_keys` | `true` | authorized_keys holds only the listed keys |
| `users_remove_home` | `false` | Delete home on `state: absent` |

## Example

```yaml
users_list:
  - name: deploy
    comment: Deploy user
    groups: [docker]
    sudo: true
    ssh_keys:
      - "ssh-ed25519 AAAA... deploy@laptop"
  - name: olduser
    state: absent
```

```bash
make role ROLE=users
make molecule ROLE=users
```

## Notes

- Add your own key and test a login **before** running `ssh_hardening` (it disables password login).
- Tags: `users`.
