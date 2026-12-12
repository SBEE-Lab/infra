import argparse
import base64
import imaplib
import json
import os
import re
import smtplib
import ssl
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

BASE = "http://127.0.0.1:8082"
IDP = "http://127.0.0.1:9100"
USING = ["urn:ietf:params:jmap:core", "urn:stalwart:jmap"]
REFUSED = re.compile(r"^You are not authorized to grant permissions: (.+)$")
MAX_GRANT_ROUNDS = 10


def call(
    auth: str,
    method: str,
    url: str,
    body: bytes | None = None,
    content_type: str = "application/json",
) -> tuple[int, bytes]:
    path = urllib.parse.urlsplit(url)._replace(scheme="", netloc="").geturl()
    request = urllib.request.Request(BASE + path, data=body, method=method)
    request.add_header("Authorization", auth)
    if body is not None:
        request.add_header("Content-Type", content_type)
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.read()


def idp(path: str, body: dict[str, Any] | None = None) -> Any:
    data = None if body is None else json.dumps(body).encode()
    with urllib.request.urlopen(IDP + path, data=data, timeout=60) as response:
        return json.loads(response.read())


def session(auth: str) -> tuple[int, dict[str, Any]]:
    status, body = call(auth, "GET", "/jmap/session")
    return status, json.loads(body) if status == 200 else {}


def methods(auth: str, api_url: str, calls: list[list[Any]]) -> tuple[int, Any]:
    payload = json.dumps({"using": USING, "methodCalls": calls}).encode()
    status, body = call(auth, "POST", api_url, payload)
    return status, json.loads(body)["methodResponses"] if status == 200 else body


def jmap(auth: str, api_url: str, calls: list[list[Any]]) -> list[list[Any]]:
    status, responses = methods(auth, api_url, calls)
    if status != 200:
        raise SystemExit(f"JMAP request failed with {status}: {responses!r}")
    for name, arguments, _ in responses:
        if name == "error":
            raise SystemExit(f"JMAP method failed: {arguments}")
    return responses


def registry(auth: str, singletons: list[str], objects: list[str]) -> dict[str, Any]:
    api_url = session(auth)[1]["apiUrl"]
    snapshot = {}
    for name in singletons:
        get = [f"x:{name}/get", {"ids": ["singleton"]}, "get"]
        snapshot[name] = jmap(auth, api_url, [get])[0][1]["list"]
    for name in objects:
        query = [f"x:{name}/query", {}, "query"]
        ids = {"resultOf": "query", "name": f"x:{name}/query", "path": "/ids"}
        get = [f"x:{name}/get", {"#ids": ids}, "get"]
        found = jmap(auth, api_url, [query, get])[1][1]["list"]
        for item in found:
            if "dnsZoneFile" in item:
                item["dnsZoneFile"] = sorted(item["dnsZoneFile"].splitlines())
        snapshot[name] = sorted(found, key=lambda item: item["id"])
    return snapshot


def personal_account(current: dict[str, Any]) -> str:
    return next(i for i, a in current["accounts"].items() if a["isPersonal"])


def rcpt(address: str) -> dict[str, Any]:
    with smtplib.SMTP(local_hostname="client.example.org", timeout=120) as smtp:
        _, banner = smtp.connect("127.0.0.1", 25)
        smtp.ehlo()
        smtp.mail("")
        code, message = smtp.rcpt(address)
    return {"banner": banner.decode(), "rcpt": [code, message.decode()]}


def deliver(address: str) -> dict[str, Any]:
    message = f"From: vendor@example.org\r\nTo: {address}\r\nSubject: test\r\n\r\nhello\r\n"
    with smtplib.SMTP(local_hostname="client.example.org", timeout=120) as smtp:
        smtp.connect("127.0.0.1", 25)
        refused = smtp.sendmail("vendor@example.org", [address], message)
    return {"refused": list(refused)}


def count(auth: str, name: str) -> dict[str, Any]:
    status, current = session(auth)
    accounts = {a["name"]: i for i, a in current.get("accounts", {}).items()}
    if name not in accounts:
        return {"status": status, "visible": False}
    query = ["Email/query", {"accountId": accounts[name], "calculateTotal": True}, "query"]
    using = ["urn:ietf:params:jmap:core", "urn:ietf:params:jmap:mail"]
    payload = json.dumps({"using": using, "methodCalls": [query]}).encode()
    _, body = call(auth, "POST", current["apiUrl"], payload)
    return {"visible": True, "total": json.loads(body)["methodResponses"][0][1]["total"]}


def blob(auth: str) -> dict[str, Any]:
    current = session(auth)[1]
    account = personal_account(current)
    data = os.urandom(65536)
    upload_url = current["uploadUrl"].replace("{accountId}", account)
    uploaded, body = call(auth, "POST", upload_url, data, "application/octet-stream")
    if uploaded not in (200, 201):
        return {"upload": uploaded, "roundtrip": False}
    download_url = (
        current["downloadUrl"]
        .replace("{accountId}", account)
        .replace("{blobId}", json.loads(body)["blobId"])
        .replace("{name}", "blob")
        .replace("{type}", "application/octet-stream")
    )
    downloaded, content = call(auth, "GET", download_url)
    return {"upload": uploaded, "download": downloaded, "roundtrip": content == data}


def app_password_create(auth: str) -> dict[str, Any]:
    status, current = session(auth)
    if status != 200:
        return {"error": f"session returned {status}"}
    account = personal_account(current)
    left_out: dict[str, bool] = {}
    for attempt in range(MAX_GRANT_ROUNDS + 1):
        body: dict[str, Any] = {"description": "mail client"}
        if left_out:
            body["permissions"] = {"@type": "Disable", "permissions": dict(left_out)}
        create = ["x:AppPassword/set", {"accountId": account, "create": {"new": body}}, "0"]
        status, responses = methods(auth, current["apiUrl"], [create])
        if status != 200:
            return {"error": f"request returned {status}"}
        name, result, _ = responses[0]
        if name == "error":
            return {"error": result.get("type"), "description": result.get("description")}
        refused = (result.get("notCreated") or {}).get("new")
        if refused is None:
            return result["created"]["new"]
        match = REFUSED.match(refused.get("description") or "")
        listed = re.sub(r" and \d+ more$", "", match.group(1)).split(", ") if match else []
        names = [name.strip() for name in listed if name.strip() not in left_out]
        if refused.get("type") != "forbidden" or attempt == MAX_GRANT_ROUNDS or not names:
            return {"error": refused.get("type"), "description": refused.get("description")}
        left_out.update(dict.fromkeys(names, True))
    raise AssertionError("unreachable")


def app_password_destroy(auth: str, credential_id: str) -> dict[str, Any]:
    current = session(auth)[1]
    destroy = {"accountId": personal_account(current), "destroy": [credential_id]}
    result = jmap(auth, current["apiUrl"], [["x:AppPassword/set", destroy, "0"]])[0][1]
    return {"destroyed": credential_id in (result.get("destroyed") or [])}


def disable(auth: str, address: str) -> dict[str, Any]:
    api_url = session(auth)[1]["apiUrl"]
    accounts = registry(auth, [], ["Account"])["Account"]
    target = next(a for a in accounts if a.get("emailAddress") == address)["id"]
    permissions = {
        "@type": "Merge",
        "enabledPermissions": {},
        "disabledPermissions": {"authenticate": True},
    }
    update = {"update": {target: {"permissions": permissions}}}
    result = jmap(auth, api_url, [["x:Account/set", update, "set"]])[0][1]
    return {"updated": target in (result.get("updated") or {}), "result": result}


def insecure_tls() -> ssl.SSLContext:
    context = ssl.create_default_context()
    context.check_hostname = False
    context.verify_mode = ssl.CERT_NONE
    return context


def imap_login(address: str, secret: str) -> dict[str, Any]:
    imap = imaplib.IMAP4_SSL("127.0.0.1", 993, ssl_context=insecure_tls(), timeout=60)
    try:
        status, _ = imap.login(address, secret)
    except imaplib.IMAP4.error as error:
        return {"ok": False, "error": str(error)}
    imap.logout()
    return {"ok": status == "OK"}


def smtp_login(address: str, secret: str) -> dict[str, Any]:
    with smtplib.SMTP("127.0.0.1", 587, "client.example.org", timeout=120) as smtp:
        smtp.starttls(context=insecure_tls())
        try:
            code, _ = smtp.login(address, secret)
        except smtplib.SMTPAuthenticationError as error:
            return {"ok": False, "code": error.smtp_code}
    return {"ok": code == 235}


def mint(claims: dict[str, Any], expires_in: int) -> str:
    return idp("/mint", {"claims": claims, "expires_in": expires_in})["token"]


def bench(claims: dict[str, Any], count: int) -> dict[str, Any]:
    return {"statuses": [session(f"Bearer {mint(claims, 300)}")[0] for _ in range(count)]}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--password-file")
    parser.add_argument("--token")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("session")
    commands.add_parser("blob")
    deliver_parser = commands.add_parser("deliver")
    deliver_parser.add_argument("address")
    count_parser = commands.add_parser("count")
    count_parser.add_argument("name")
    rcpt_parser = commands.add_parser("rcpt")
    rcpt_parser.add_argument("address")
    registry_parser = commands.add_parser("registry")
    registry_parser.add_argument("--singletons", nargs="*", default=[])
    registry_parser.add_argument("--objects", nargs="*", default=[])
    mint_parser = commands.add_parser("mint")
    mint_parser.add_argument("claims", type=json.loads)
    mint_parser.add_argument("--expires-in", type=int, default=300)
    commands.add_parser("idp-stats")
    bench_parser = commands.add_parser("bench")
    bench_parser.add_argument("claims", type=json.loads)
    bench_parser.add_argument("--count", type=int, required=True)
    commands.add_parser("app-password-create")
    destroy_parser = commands.add_parser("app-password-destroy")
    destroy_parser.add_argument("id")
    disable_parser = commands.add_parser("disable")
    disable_parser.add_argument("address")
    for login in ("imap-login", "smtp-login"):
        login_parser = commands.add_parser(login)
        login_parser.add_argument("address")
        login_parser.add_argument("secret")
    args = parser.parse_args()

    auth = ""
    if args.token:
        auth = f"Bearer {args.token}"
    elif args.password_file:
        with open(args.password_file) as file:
            password = file.read().strip()
        auth = "Basic " + base64.b64encode(f"admin:{password}".encode()).decode()

    if args.command == "session":
        status, current = session(auth)
        accounts = [a["name"] for a in current.get("accounts", {}).values()]
        result: Any = {"status": status, "accounts": accounts}
    elif args.command == "registry":
        result = registry(auth, args.singletons, args.objects)
    elif args.command == "rcpt":
        result = rcpt(args.address)
    elif args.command == "blob":
        result = blob(auth)
    elif args.command == "deliver":
        result = deliver(args.address)
    elif args.command == "count":
        result = count(auth, args.name)
    elif args.command == "mint":
        result = {"token": mint(args.claims, args.expires_in)}
    elif args.command == "idp-stats":
        result = idp("/stats")
    elif args.command == "bench":
        result = bench(args.claims, args.count)
    elif args.command == "app-password-create":
        result = app_password_create(auth)
    elif args.command == "app-password-destroy":
        result = app_password_destroy(auth, args.id)
    elif args.command == "disable":
        result = disable(auth, args.address)
    elif args.command == "imap-login":
        result = imap_login(args.address, args.secret)
    else:
        result = smtp_login(args.address, args.secret)
    print(json.dumps(result))


if __name__ == "__main__":
    main()
