#!/bin/bash -x


# --- Configuration ---
CLUSTER_API_SERVER="https://10.2.2.10:6443"  # Replace with your cluster's API server URL
CLUSTER_NAME="testcluster" # Replace with your cluster name
USER_NAME="trainer"  # The username for the new user
CA_FILE=/etc/kubernetes/pki/ca.crt


function generate_keys() {
  local user="$1"
  echo "Generating keys for user: $user"
  openssl genrsa -out "$user.key" 2048
  openssl req -new -key "$user.key" -out "$user.csr" -subj "/CN=$user"
  echo "Please save the following certificate authority's CA bundle. You'd need this for the kubeconfig file"
  openssl x509 -req -days 365 -in "$user.csr" -signkey "$user.key" -out "$user.crt"
   
  cat > "csr-$user.yaml" << EOF
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata:
 name: $user
spec:
 request: $(base64 -w0 < "$user.csr")
 signerName: kubernetes.io/kube-apiserver-client
 usages:
 - client auth

EOF

  echo "Key and Certificate generation complete."
}

function create_kubeconfig() {
  local user="$1"

  echo "Creating kubeconfig file for user: $user"

  cat > "$user.kubeconfig" <<EOF
apiVersion: v1
kind: Config
preferences: {}
clusters:
- cluster:
    certificate-authority-data: $(base64 -w0 <  "$CA_FILE")
    server: $CLUSTER_API_SERVER
  name: $CLUSTER_NAME
contexts:
- context:
    cluster: $CLUSTER_NAME
    user: $user
    namespace: $user
  name: $user-context
current-context: $user-context
users:
- name: $user
  user:
    client-certificate-data: $(base64 -w0 < "$user.crt")
    client-key-data: $(base64 -w0 < "$user.key")
EOF

  echo "Kubeconfig file created: $user.kubeconfig"
}


function create_namespace_and_role() {
  local user="$1"
  local namespace="$2"

  echo "Send and approve CSR in K8s"

  kubectl delete csr $user || echo "not exist csr"
  kubectl delete  namespace $user || echo "not exist namespace"
  kubectl delete clusterrolebinding "$user-rb" || echo "not exist rolebinding"
  kubectl apply -f csr-$user.yaml
  kubectl certificate  approve $user
  sleep 1
  kubectl get csr $user -o yaml|yq -e '.status.certificate'|tr -d '"'|base64 -d > $user.crt


  echo "Creating namespace: $namespace"
  kubectl create namespace "$namespace" || echo "Allready created"
 # echo "Create clusterrole for $user"
 # kubectl create -f cluster-role.yaml 
  
  echo "Creating clusterrolebinding for user to cluster for  $user"
  kubectl create clusterrolebinding "$user-rb" \
    --clusterrole="admin"  --user "$user"

  echo "Namespace and clusterrolebinding created/recreated successfully."
}

# --- Main Script ---

# 1. Generate Keys
generate_keys "$USER_NAME"

# 2. Create Namespace and Role
create_namespace_and_role "$USER_NAME"  "$USER_NAME"


# 3. Create Kubeconfig
create_kubeconfig "$USER_NAME"

echo "User setup complete."


exit 0
