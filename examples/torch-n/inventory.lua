-- Set this OpenSSH alias to your existing, verified Ubuntu host.
return {
    hosts = {
        builder = {
            ssh = "torch-n-cpu",
            platform = "linux-x64",
            groups = {"build", "cpu"}
        }
    }
}
