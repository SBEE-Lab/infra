import argparse
import base64
import json
import secrets
import threading
import time
from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any

import jwt
from cryptography.hazmat.primitives.asymmetric import rsa

KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)
KID = secrets.token_hex(8)
COUNTS: Counter[str] = Counter()
LOCK = threading.Lock()


def b64url(number: int) -> str:
    raw = number.to_bytes((number.bit_length() + 7) // 8, "big")
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode()


def jwks() -> dict[str, Any]:
    public = KEY.public_key().public_numbers()
    key = {"kty": "RSA", "use": "sig", "alg": "RS256", "kid": KID}
    return {"keys": [key | {"n": b64url(public.n), "e": b64url(public.e)}]}


class Provider:
    def __init__(self, base: str, slug: str, client_id: str) -> None:
        self.base = base
        self.client_id = client_id
        self.issuer = f"{base}/application/o/{slug}/"
        self.routes = {
            f"/application/o/{slug}/.well-known/openid-configuration": "discovery",
            f"/application/o/{slug}/jwks/": "jwks",
            "/application/o/userinfo/": "userinfo",
            "/mint": "mint",
            "/stats": "stats",
        }

    def discovery(self) -> dict[str, Any]:
        return {
            "issuer": self.issuer,
            "authorization_endpoint": f"{self.base}/application/o/authorize/",
            "token_endpoint": f"{self.base}/application/o/token/",
            "userinfo_endpoint": f"{self.base}/application/o/userinfo/",
            "jwks_uri": f"{self.issuer}jwks/",
            "response_types_supported": ["code"],
            "grant_types_supported": ["authorization_code", "refresh_token"],
            "id_token_signing_alg_values_supported": ["RS256"],
            "scopes_supported": [
                "openid",
                "email",
                "profile",
                "offline_access",
                "urn:ietf:params:oauth:scope:mail",
                "urn:ietf:params:oauth:scope:contacts",
                "urn:ietf:params:oauth:scope:calendars",
                "urn:ietf:params:oauth:scope:files",
                "urn:stalwart:oauth:scope:security",
            ],
            "code_challenge_methods_supported": ["plain", "S256"],
        }

    def mint(self, request: dict[str, Any]) -> str:
        now = int(time.time())
        claims: dict[str, Any] = {
            "iss": self.issuer,
            "sub": secrets.token_hex(32),
            "aud": self.client_id,
            "exp": now + int(request.get("expires_in", 300)),
            "iat": now,
            "auth_time": now,
            "acr": "goauthentik.io/providers/oauth2/default",
            "jti": secrets.token_hex(20),
            "azp": self.client_id,
            "uid": secrets.token_hex(20),
        }
        claims.update(request.get("claims", {}))
        claims = {name: value for name, value in claims.items() if value is not None}
        return jwt.encode(claims, KEY, algorithm="RS256", headers={"kid": KID})

    def userinfo(self, authorization: str) -> dict[str, Any] | None:
        token = authorization.removeprefix("Bearer ")
        try:
            claims = jwt.decode(
                token,
                KEY.public_key(),
                algorithms=["RS256"],
                issuer=self.issuer,
                options={"verify_aud": False},
            )
        except jwt.InvalidTokenError:
            return None
        if claims.get("shared_local_part"):
            return {"sub": claims["sub"], "email": claims.get("email")}
        return {"sub": claims["sub"], "mail_name": claims["sub"]}


def handler(provider: Provider) -> type[BaseHTTPRequestHandler]:
    class Handler(BaseHTTPRequestHandler):
        def reply(self, status: int, body: Any) -> None:
            payload = json.dumps(body).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        def route(self) -> str:
            name = provider.routes.get(self.path.split("?", 1)[0], "unknown")
            with LOCK:
                COUNTS[name] += 1
            return name

        def do_GET(self) -> None:
            name = self.route()
            if name == "discovery":
                self.reply(200, provider.discovery())
            elif name == "jwks":
                self.reply(200, jwks())
            elif name == "userinfo":
                claims = provider.userinfo(self.headers.get("Authorization", ""))
                if claims is None:
                    self.reply(401, {})
                else:
                    self.reply(200, claims)
            elif name == "stats":
                with LOCK:
                    self.reply(200, dict(COUNTS))
            else:
                self.reply(404, {})

        def do_POST(self) -> None:
            if self.route() != "mint":
                self.reply(404, {})
                return
            length = int(self.headers.get("Content-Length", "0"))
            request = json.loads(self.rfile.read(length) or b"{}")
            self.reply(200, {"token": provider.mint(request)})

        def log_message(self, format: str, *args: Any) -> None:
            pass

    return Handler


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--slug", required=True)
    parser.add_argument("--client-id", required=True)
    args = parser.parse_args()
    base = f"http://127.0.0.1:{args.port}"
    provider = Provider(base, args.slug, args.client_id)
    ThreadingHTTPServer(("127.0.0.1", args.port), handler(provider)).serve_forever()


if __name__ == "__main__":
    main()
