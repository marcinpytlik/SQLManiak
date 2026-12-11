SELECT ORIGINAL_LOGIN() AS OriginalLogin, SUSER_SNAME() AS SecurityContext,
       CONNECTIONPROPERTY('auth_scheme') AS AuthScheme,
       CONNECTIONPROPERTY('net_transport') AS Transport,
       CONNECTIONPROPERTY('local_tcp_port') AS LocalPort,
       SESSION_CONTEXT(N'BusinessUser') AS BusinessUser;

SELECT s.session_id,s.original_login_name,s.login_name,s.host_name,
       s.program_name,c.auth_scheme,c.client_net_address,c.local_tcp_port
FROM sys.dm_exec_sessions AS s
JOIN sys.dm_exec_connections AS c ON c.session_id=s.session_id
WHERE s.is_user_process=1;
