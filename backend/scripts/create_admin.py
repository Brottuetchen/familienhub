"""Creates the first admin account from the command line (instead of the setup page).

    python -m scripts.create_admin                                 # asks for everything
    python -m scripts.create_admin <username> <email> <password>
    FAMILIENHUB_ADMIN_USER=... FAMILIENHUB_ADMIN_EMAIL=... FAMILIENHUB_ADMIN_PASSWORD=... python -m scripts.create_admin

Locked out of an existing account? Use scripts.reset_password.
"""

from __future__ import annotations

import getpass
import os
import re
import sys

from app.core.database import SessionLocal, init_db
from app.core.security import get_password_hash
from app.models.user import ROLE_ADMIN, User

MIN_PASSWORD = 10  # same rule as the setup page


def main() -> int:
    init_db()
    with SessionLocal() as db:
        if len(sys.argv) >= 4:
            username, email, password = sys.argv[1], sys.argv[2], sys.argv[3]
        else:
            username = os.getenv("FAMILIENHUB_ADMIN_USER") or _prompt("Username", "admin")
            email = os.getenv("FAMILIENHUB_ADMIN_EMAIL") or _prompt("Email", "admin@example.com")
            password = os.getenv("FAMILIENHUB_ADMIN_PASSWORD") or _prompt_password()

        username = username.strip().lower()  # sign-in compares lowercase
        if not re.fullmatch(r"[a-z0-9._-]{2,40}", username):
            print("Username: 2 to 40 characters, a-z, 0-9 and . _ - only.")
            return 1
        if len(password) < MIN_PASSWORD:
            print(f"The password needs at least {MIN_PASSWORD} characters.")
            return 1
        if db.query(User).filter((User.username == username) | (User.email == email)).first():
            print(f"The username '{username}' or the email address is already taken.")
            return 1

        db.add(User(username=username, email=email, hashed_password=get_password_hash(password),
                    full_name="Administrator", role=ROLE_ADMIN, is_admin=True))
        db.commit()
        print(f"Admin '{username}' created.")
        return 0


def _prompt(label: str, default: str) -> str:
    if not sys.stdin.isatty():
        return default
    return input(f"{label} [{default}]: ").strip() or default


def _prompt_password() -> str:
    if not sys.stdin.isatty():
        raise SystemExit("Set FAMILIENHUB_ADMIN_PASSWORD (no terminal).")
    while True:
        password = getpass.getpass("Password: ")
        if len(password) < MIN_PASSWORD:
            print(f"The password needs at least {MIN_PASSWORD} characters.")
        elif password == getpass.getpass("Repeat password: "):
            return password
        else:
            print("The passwords do not match.")


if __name__ == "__main__":
    raise SystemExit(main())
