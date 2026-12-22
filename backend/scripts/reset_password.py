"""One-time code for a person who cannot sign in, for example the only admin.

    docker compose exec familienhub python -m scripts.reset_password            # lists the usernames
    docker compose exec familienhub python -m scripts.reset_password <username>

Enter the code in the app under "Redeem invite" and choose a new password. It works once, for 7 days.
"""

from __future__ import annotations

import sys

from app.core.database import SessionLocal, init_db
from app.models.user import User
from app.routers.invites import reset_code


def main(argv: list[str]) -> int:
    init_db()
    with SessionLocal() as db:
        if len(argv) != 1:
            print("Usage: python -m scripts.reset_password <username>\n\nPeople on this hub:")
            for u in db.query(User).order_by(User.id):
                print(f"  {u.username}  ({u.role}{'' if u.is_active else ', deactivated'})")
            return 2
        user = db.query(User).filter(User.username == argv[0].strip().lower()).first()
        if not user:
            print(f"There is no person with the username '{argv[0]}'.")
            return 1
        if not user.is_active:
            print(f"'{user.username}' is deactivated. An admin has to switch the account on first.")
            return 1
        inv, code = reset_code(db, user)
        print(f"Code for {user.username}: {code}\nValid until {inv.expires_at:%Y-%m-%d}. "
              'In the app: "Redeem invite", enter the code and choose a new password.')
        return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
