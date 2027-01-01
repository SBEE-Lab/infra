{ datasources }:
let
  inherit (datasources) prometheus;
in
{
  uid = "sjanglab-ai-resources";
  title = "SjangLab AI Resources";
  tags = [
    "infra"
    "ai"
  ];
  timezone = "browser";
  schemaVersion = 41;
  version = 1;
  refresh = "30s";
  time = {
    from = "now-6h";
    to = "now";
  };
  templating.list = [ ];
  annotations.list = [ ];
  panels = [
    {
      id = 2;
      title = "psi CPU busy";
      type = "gauge";
      datasource = prometheus;
      gridPos = {
        h = 8;
        w = 12;
        x = 0;
        y = 0;
      };
      fieldConfig.defaults = {
        unit = "percent";
        min = 0;
        max = 100;
      };
      targets = [
        {
          refId = "A";
          datasource = prometheus;
          expr = ''100 - cpu_usage_idle{host="psi", cpu="cpu-total"}'';
        }
      ];
    }
    {
      id = 3;
      title = "psi memory available";
      type = "gauge";
      datasource = prometheus;
      gridPos = {
        h = 8;
        w = 12;
        x = 12;
        y = 0;
      };
      fieldConfig.defaults = {
        unit = "percent";
        min = 0;
        max = 100;
      };
      targets = [
        {
          refId = "A";
          datasource = prometheus;
          expr = ''100 * mem_available{host="psi"} / mem_total{host="psi"}'';
        }
      ];
    }
    {
      id = 6;
      title = "GPU utilization";
      type = "timeseries";
      datasource = prometheus;
      gridPos = {
        h = 8;
        w = 8;
        x = 0;
        y = 8;
      };
      fieldConfig.defaults = {
        unit = "percentunit";
        min = 0;
        max = 1;
      };
      targets = [
        {
          refId = "A";
          datasource = prometheus;
          expr = ''nvidia_smi_utilization_gpu_ratio{job="nvidia-gpu"}'';
          legendFormat = "{{uuid}}";
        }
      ];
    }
    {
      id = 7;
      title = "GPU memory used";
      type = "timeseries";
      datasource = prometheus;
      gridPos = {
        h = 8;
        w = 8;
        x = 8;
        y = 8;
      };
      fieldConfig.defaults = {
        unit = "bytes";
        min = 0;
      };
      targets = [
        {
          refId = "A";
          datasource = prometheus;
          expr = ''nvidia_smi_memory_used_bytes{job="nvidia-gpu"}'';
          legendFormat = "{{uuid}} used";
        }
        {
          refId = "B";
          datasource = prometheus;
          expr = ''nvidia_smi_memory_total_bytes{job="nvidia-gpu"}'';
          legendFormat = "{{uuid}} total";
        }
      ];
    }
    {
      id = 8;
      title = "GPU temperature / power";
      type = "timeseries";
      datasource = prometheus;
      gridPos = {
        h = 8;
        w = 8;
        x = 16;
        y = 8;
      };
      fieldConfig.defaults.min = 0;
      targets = [
        {
          refId = "A";
          datasource = prometheus;
          expr = ''nvidia_smi_temperature_gpu{job="nvidia-gpu"}'';
          legendFormat = "{{uuid}} °C";
        }
        {
          refId = "B";
          datasource = prometheus;
          expr = ''nvidia_smi_power_draw_watts{job="nvidia-gpu"}'';
          legendFormat = "{{uuid}} W";
        }
      ];
    }
  ];
}
