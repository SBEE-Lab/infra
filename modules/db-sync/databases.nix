{ lib, ... }:
let
  # NCBI FTP limits concurrent connections; restrict rclone accordingly
  ncbiFtpArgs = [
    "--transfers=1"
    "--checkers=1"
    "--multi-thread-streams=0"
    "--retries=10"
    "--retries-sleep=30s"
    "--low-level-retries=20"
    "--timeout=5m"
    "--contimeout=60s"
    "--ftp-idle-timeout=60s"
  ];

  blastSyncSubdir = ".staging";
  blastPostSync = ''
    failed=0
    for f in .staging/*.tar.gz; do
      [ -f "$f" ] || continue
      md5="$f.md5"
      if [ -f "$md5" ]; then
        if ! (cd .staging && md5sum -c "$(basename "$md5")"); then
          echo "MD5 FAILED: $f — removing both files for re-download"
          rm -f "$f" "$md5"
          failed=1
    # Verify MD5 checksums before extraction; delete corrupt files so
    # rclone re-downloads them on the next sync run.
          continue
        fi
      else
        echo "WARNING: no checksum file for $f — skipping verification"
      fi
      echo "Extracting $f ..."
      tar xzf "$f"
    done
    if [ "$failed" -ne 0 ]; then
      echo "Some files failed MD5 verification and were removed."
      echo "They will be re-downloaded on the next sync."
      exit 1
    fi
  '';
in
{
  services.db-sync.databases = {
    blast-nr = {
      enable = lib.mkDefault false;
      syncUrl = "ncbi:blast/db/";
      syncSubdir = blastSyncSubdir;
      syncArgs = ncbiFtpArgs ++ [
        "--filter"
        "+ nr.*.tar.gz"
        "--filter"
        "+ nr.*.tar.gz.md5"
        "--filter"
        "- *"
      ];
      postSync = blastPostSync;
      schedule = lib.mkDefault "weekly";
    };

    blast-nt = {
      enable = lib.mkDefault false;
      syncUrl = "ncbi:blast/db/";
      syncSubdir = blastSyncSubdir;
      syncArgs = ncbiFtpArgs ++ [
        "--filter"
        "+ nt.*.tar.gz"
        "--filter"
        "+ nt.*.tar.gz.md5"
        "--filter"
        "- *"
      ];
      postSync = blastPostSync;
      schedule = lib.mkDefault "weekly";
    };

    blast-refseq-protein = {
      enable = lib.mkDefault false;
      syncUrl = "ncbi:blast/db/";
      syncSubdir = blastSyncSubdir;
      syncArgs = ncbiFtpArgs ++ [
        "--filter"
        "+ refseq_protein.*.tar.gz"
        "--filter"
        "+ refseq_protein.*.tar.gz.md5"
        "--filter"
        "- *"
      ];
      postSync = blastPostSync;
      schedule = lib.mkDefault "weekly";
    };

    blast-swissprot = {
      enable = lib.mkDefault false;
      syncUrl = "ncbi:blast/db/";
      syncSubdir = blastSyncSubdir;
      syncArgs = ncbiFtpArgs ++ [
        "--filter"
        "+ swissprot.tar.gz"
        "--filter"
        "+ swissprot.tar.gz.md5"
        "--filter"
        "+ swissprot-prot-metadata.json"
        "--filter"
        "- *"
      ];
      postSync = blastPostSync;
      schedule = lib.mkDefault "weekly";
    };

    uniref90 = {
      enable = lib.mkDefault false;
      syncUrl = "ebi:pub/databases/uniprot/uniref/uniref90/";
      syncArgs = [
        "--filter"
        "+ uniref90.fasta.gz"
        "--filter"
        "+ uniref90.xml.gz"
        "--filter"
        "- *"
      ];
      schedule = lib.mkDefault "monthly";
    };

    uniref100 = {
      enable = lib.mkDefault false;
      syncUrl = "ebi:pub/databases/uniprot/uniref/uniref100/";
      syncArgs = [
        "--filter"
        "+ uniref100.fasta.gz"
        "--filter"
        "+ uniref100.xml.gz"
        "--filter"
        "- *"
      ];
      schedule = lib.mkDefault "monthly";
    };

    pdb = {
      enable = lib.mkDefault false;
      syncUrl = "pdbj:pub/pdb/data/structures/divided/pdb/";
      schedule = lib.mkDefault "weekly";
    };

    pdb-mmcif = {
      enable = lib.mkDefault false;
      syncUrl = "pdbj:pub/pdb/data/structures/divided/mmCIF/";
      schedule = lib.mkDefault "weekly";
    };

    rnacentral = {
      # Protein Data Bank — PDBj Japan mirror (closest to KREN)
      # https://pdbj.org/info/archive
      enable = lib.mkDefault false;
      syncUrl = "ebi:pub/databases/RNAcentral/current_release/";
      schedule = lib.mkDefault "monthly";
    };

    alphafold = {
      enable = lib.mkDefault false;
      syncUrl = "gs://public-datasets-deepmind-alphafold-v4";
      syncArgs = [
        "--transfers=8"
        "--checkers=8"
      ];
      schedule = lib.mkDefault "quarterly";
    };

    pfam = {
      enable = lib.mkDefault false;
      syncUrl = "ebi:pub/databases/Pfam/current_release/";
      schedule = lib.mkDefault "monthly";
    };

    rfam = {
      enable = lib.mkDefault false;
      syncUrl = "ebi:pub/databases/Rfam/CURRENT/";
      schedule = lib.mkDefault "monthly";
    };

    interpro = {
      enable = lib.mkDefault false;
      syncUrl = "ebi:pub/databases/interpro/current_release/";
      schedule = lib.mkDefault "monthly";
    };
  };
}
