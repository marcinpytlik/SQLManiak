SELECT s.session_id,s.original_login_name,s.program_name,c.auth_scheme,c.encrypt_option,c.connection_id,c.connect_time
FROM sys.dm_exec_sessions s JOIN sys.dm_exec_connections c ON s.session_id=c.session_id
WHERE s.program_name LIKE N'InsideKerberos10-%';
