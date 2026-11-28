-- Run from remote SSMS as the ordinary lab user.
SET NOCOUNT ON;
SELECT @@SERVERNAME AS ServerName, ORIGINAL_LOGIN() AS OriginalLogin,
       SUSER_SNAME() AS SecurityContext, DB_NAME() AS DatabaseName,
       USER_NAME() AS DatabaseUser, @@SPID AS SessionId;
SELECT name,type,usage,sid FROM sys.login_token;
SELECT name,type,usage,sid FROM sys.user_token;
SELECT HAS_PERMS_BY_NAME(NULL,NULL,'CONNECT SQL') AS CanConnect;
-- The current session can use CONNECTIONPROPERTY without server-wide DMV rights.
SELECT CONNECTIONPROPERTY('auth_scheme') AS AuthScheme,
       CONNECTIONPROPERTY('net_transport') AS NetTransport,
       CONNECTIONPROPERTY('local_tcp_port') AS LocalTcpPort;
