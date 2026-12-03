# Architecture Overview

## Runtime & Deployment Progression

- **Primary Runtime:** Rootless Podman (`podman compose`) on Ubuntu, targeting Oracle Cloud Always Free compute instances.
- **Reverse Proxy & TLS:** `odoo` exposes port `8069` on the host for local testing or fronting by a reverse proxy (e.g., Caddy or Nginx) with `proxy_mode = True` enabled in `config/odoo.conf`.
- **Database Isolation:** `db` (`postgres:16`) runs on the internal Compose network without a public host port mapping.
- **Future Path (Quadlets & Kubernetes YAML):**
  - **Podman Quadlets:** Migrate Compose services to systemd-managed `.container`, `.volume`, and `.network` unit files under `~/.config/containers/systemd/` for native rootless service management.
  - **Kubernetes-Style Manifests:** Generate portable pod specs from the running stack via `podman kube generate` and run them with `podman kube play` (or systemd `podman-kube@.service`) when moving toward single-pod or multi-node orchestration.

## Project & Delivery Workflow

- **Odoo:** Track high-level project milestones, deliverables, and billing/invoicing.
- **GitHub:** Manage granular engineering work using parent issues, sub-issues, and pull requests linked to code changes in this repository.

## Persistence & Repository Hygiene

- **Named Volumes:**
  - `odoo_db_data` -> `/var/lib/postgresql/data` (PostgreSQL database files)
  - `odoo_web_data` -> `/var/lib/odoo` (Odoo filestore, sessions, and runtime data)
- **Version Control:** Keep configuration (`config/odoo.conf`), custom add-ons (`addons/`), Compose definitions (`compose.yaml`), and documentation (`notes/`) in Git.
- **Secrets Management:** Exclude `.env` and `*.local` files via `.gitignore`. Supply runtime credentials through environment variables (`ODOO_DB_USER`, `ODOO_DB_PASSWORD`) and replace the placeholder `admin_passwd` in `config/odoo.conf` outside of committed defaults before production deployment.
