#!/bin/bash -x


# --- Configuration ---
CLUSTER_API_SERVER="https://10.2.2.10:6443"  # Replace with your cluster's API server URL
CLUSTER_NAME="testcluster" # Replace with your cluster name
USER_NAME="test1"  # The username for the new user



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
    certificate-authority-data: $(base64 -w0 <  "/etc/kubernetes/pki/ca.crt")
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
  kubectl delete rolebinding "$user-$namespace-rb" || echo "not exist rolebinding"
  kubectl apply -f csr-$user.yaml
  kubectl certificate  approve $user
  sleep 1
  kubectl get csr $user -o yaml|yq -e '.status.certificate'|tr -d '"'|base64 -d > $user.crt


  echo "Creating namespace: $namespace"
  kubectl create namespace "$namespace" || echo "Allready created"
  echo "Create role for $namespace namespace"
  kubectl create -f ns-role.yaml -n $namespace
  echo "Creating rolebinding for user to access only $namespace"
  kubectl create rolebinding "$user-$namespace-rb" \
    --role="admin" \
    --namespace "$namespace" \
    --user "$user"

  echo "Namespace, role and rolebinding created/recreated successfully."
}

# --- Main Script ---
for i in $(seq 1 35); do
  # 1. Generate Keys
  generate_keys "student$i"

  # 2. Create Namespace and Role
  create_namespace_and_role "student$i"  "student$i"


  # 3. Create Kubeconfig
  create_kubeconfig "student$i"

  echo "User student$i  setup complete."


done
 
rm csr-*.yaml
