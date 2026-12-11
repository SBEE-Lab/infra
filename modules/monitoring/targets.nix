{
  authentik = {
    host = "eta";
    url = "https://auth.sjanglab.org";
    response = "immediate";
    failureFor = "5m";
  };
  nextcloud = {
    host = "tau";
    url = "https://cloud.sjanglab.org/status.php";
    response = "immediate";
    failureFor = "5m";
  };
  vaultwarden = {
    host = "eta";
    url = "https://vault.sjanglab.org/alive";
    response = "immediate";
    failureFor = "5m";
  };
  paperless = {
    host = "tau";
    url = "https://paperless.sjanglab.org/accounts/login/";
    access = "private";
    response = "business-hours";
    failureFor = "15m";
  };
  gatus = {
    host = "eta";
    url = "https://status.sjanglab.org";
    response = "observe";
    failureFor = "15m";
  };
  grafana = {
    host = "rho";
    url = "https://logging.sjanglab.org";
    # HTTPS/login smoke only; rho-local Gatus also checks Grafana health.
    response = "observe";
    failureFor = "15m";
  };
}
