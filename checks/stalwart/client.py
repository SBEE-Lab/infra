import argparse
import base64
import json
import os
import smtplib
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

BASE = "http://127.0.0.1:8082"
USING = ["urn:ietf:params:jmap:core", "urn:stalwart:jmap"]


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


def session(auth: str) -> tuple[int, dict[str, Any]]:
    status, body = call(auth, "GET", "/jmap/session")
    return status, json.loads(body) if status == 200 else {}


def jmap(auth: str, api_url: str, calls: list[list[Any]]) -> list[list[Any]]:
    payload = json.dumps({"using": USING, "methodCalls": calls}).encode()
    status, body = call(auth, "POST", api_url, payload)
    if status != 200:
        raise SystemExit(f"JMAP request failed with {status}: {body!r}")
    responses = json.loads(body)["methodResponses"]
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


def rcpt(address: str) -> dict[str, Any]:
    with smtplib.SMTP(local_hostname="client.example.org", timeout=120) as smtp:
        _, banner = smtp.connect("127.0.0.1", 25)
        smtp.ehlo()
        smtp.mail("")
        code, message = smtp.rcpt(address)
    return {"banner": banner.decode(), "rcpt": [code, message.decode()]}


def blob(auth: str) -> dict[str, Any]:
    current = session(auth)[1]
    account = next(i for i, a in current["accounts"].items() if a["isPersonal"])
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


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--password-file", required=True)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("session")
    commands.add_parser("blob")
    rcpt_parser = commands.add_parser("rcpt")
    rcpt_parser.add_argument("address")
    registry_parser = commands.add_parser("registry")
    registry_parser.add_argument("--singletons", nargs="*", default=[])
    registry_parser.add_argument("--objects", nargs="*", default=[])
    args = parser.parse_args()

    with open(args.password_file) as file:
        password = file.read().strip()
    auth = "Basic " + base64.b64encode(f"admin:{password}".encode()).decode()

    if args.command == "session":
        result: Any = {"status": session(auth)[0]}
    elif args.command == "registry":
        result = registry(auth, args.singletons, args.objects)
    elif args.command == "rcpt":
        result = rcpt(args.address)
    else:
        result = blob(auth)
    print(json.dumps(result))


if __name__ == "__main__":
    main()
