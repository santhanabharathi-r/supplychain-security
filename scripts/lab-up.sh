#!/usr/bin/env bash
# Creates a TLS local registry, the kind cluster, and installs Kyverno.
# Everything is lab-only: the CA below is throwaway and never added to your
# system trust store.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need docker kind kubectl helm openssl

mkdir -p "${TLS_DIR}"

log "Creating lab CA and registry certificate (if missing)"
if [ ! -f "${TLS_DIR}/server.crt" ]; then
  cat > "${TLS_DIR}/ca.cnf" <<'CNF'
[req]
distinguished_name = dn
x509_extensions = v3_ca
prompt = no
[dn]
CN = supplychain-lab-ca
[v3_ca]
basicConstraints = critical,CA:TRUE
keyUsage = critical,keyCertSign,cRLSign
subjectKeyIdentifier = hash
CNF
  cat > "${TLS_DIR}/server.ext" <<EXT
basicConstraints = CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = serverAuth
subjectAltName = DNS:${REG_NAME},DNS:localhost,IP:127.0.0.1
EXT
  openssl ecparam -name prime256v1 -genkey -noout -out "${TLS_DIR}/ca.key"
  openssl req -x509 -new -key "${TLS_DIR}/ca.key" -sha256 -days 30 \
    -config "${TLS_DIR}/ca.cnf" -out "${TLS_DIR}/ca.crt"
  openssl ecparam -name prime256v1 -genkey -noout -out "${TLS_DIR}/server.key"
  openssl req -new -key "${TLS_DIR}/server.key" -subj "/CN=${REG_NAME}" -out "${TLS_DIR}/server.csr"
  openssl x509 -req -in "${TLS_DIR}/server.csr" -CA "${TLS_DIR}/ca.crt" -CAkey "${TLS_DIR}/ca.key" \
    -CAcreateserial -days 30 -sha256 -extfile "${TLS_DIR}/server.ext" -out "${TLS_DIR}/server.crt"
  chmod 600 "${TLS_DIR}"/*.key
fi

log "Starting TLS registry (${REG_NAME})"
if [ "$(docker inspect -f '{{index .Config.Labels "lab.tls"}}' "${REG_NAME}" 2>/dev/null || true)" != "1" ]; then
  docker rm -f "${REG_NAME}" >/dev/null 2>&1 || true
  # Bound to loopback only: the lab registry has no auth and must not be
  # reachable from other machines on your network.
  docker run -d --restart=always --name "${REG_NAME}" --label lab.tls=1 \
    -p "127.0.0.1:${REG_HOST_PORT}:5000" \
    -v "${TLS_DIR}:/certs:ro" \
    -e REGISTRY_HTTP_TLS_CERTIFICATE=/certs/server.crt \
    -e REGISTRY_HTTP_TLS_KEY=/certs/server.key \
    "${REGISTRY_IMAGE}" >/dev/null
fi

log "Creating kind cluster ${CLUSTER_NAME}"
if ! kind get clusters 2>/dev/null | grep -qx "${CLUSTER_NAME}"; then
  kind create cluster --config "${ROOT}/kind/cluster.yaml"
fi

log "Connecting registry to the kind network and trusting the lab CA on nodes"
docker network connect kind "${REG_NAME}" 2>/dev/null || true
for node in $(kind get nodes --name "${CLUSTER_NAME}"); do
  dir="/etc/containerd/certs.d/${REG_CLUSTER_HOST}"
  docker exec "${node}" mkdir -p "${dir}"
  docker cp "${TLS_DIR}/ca.crt" "${node}:${dir}/ca.crt"
  printf 'server = "https://%s"\n\n[host."https://%s"]\n  capabilities = ["pull", "resolve"]\n  ca = "%s/ca.crt"\n' \
    "${REG_CLUSTER_HOST}" "${REG_CLUSTER_HOST}" "${dir}" |
    docker exec -i "${node}" sh -c "cat > ${dir}/hosts.toml"
done

kubectl config use-context "kind-${CLUSTER_NAME}" >/dev/null

log "Giving Kyverno the lab CA (so it can read signatures from the registry over TLS)"
kubectl create namespace kyverno --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n kyverno create configmap lab-registry-ca --from-file=ca.crt="${TLS_DIR}/ca.crt" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null

log "Installing Kyverno chart ${KYVERNO_CHART_VERSION}"
helm repo add kyverno https://kyverno.github.io/kyverno/ >/dev/null 2>&1 || true
helm repo update kyverno >/dev/null
helm upgrade --install kyverno kyverno/kyverno \
  --namespace kyverno --create-namespace \
  --version "${KYVERNO_CHART_VERSION}" \
  --values "${ROOT}/kind/kyverno-values.yaml" \
  --wait --timeout 6m

log "Lab is up. Next: make fixtures && make policies && make test"
