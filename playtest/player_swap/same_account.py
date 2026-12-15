"""Report whether this Mac's two offline DST processes can coexist on one server."""
from local import Rig, contents


def probe(rig):
    rig.start()
    rig.client("A", "wilson")
    try:
        rig.client("B", "willow", extra=("-lan",))
        rig.marker("Master", """
assert(#AllPlayers==2 and AllPlayers[1].userid~=AllPlayers[2].userid)
print("[Duo] two distinct users")
""", "two distinct users")
    except (ConnectionError, TimeoutError, RuntimeError):
        log = contents(rig.logs["Master"])
        if "Existing connection present" not in log or "ID_DST_LOGGED_IN_SOMEWHERE_ELSE" not in log:
            raise
        print("Same-world test blocked. Both clients presented the same offline user ID.")


if __name__ == "__main__":
    with Rig() as world:
        probe(world)
