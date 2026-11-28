-- Read-only administrator diagnostics, SQL A and B.
SELECT @@SERVERNAME AS InstanceName, servicename, service_account FROM sys.dm_server_services;
SELECT name,provider,data_source,is_data_access_enabled FROM sys.servers WHERE is_linked=1;
SELECT s.name,l.local_principal_id,l.uses_self_credential,l.remote_name
FROM sys.linked_logins l JOIN sys.servers s ON s.server_id=l.server_id;
SELECT c.session_id,s.original_login_name,s.host_name,c.auth_scheme,c.net_transport,
       c.client_net_address,c.local_tcp_port
FROM sys.dm_exec_connections c JOIN sys.dm_exec_sessions s ON s.session_id=c.session_id
WHERE s.is_user_process=1;
-- Requires appropriate server-level diagnostic permissions.
