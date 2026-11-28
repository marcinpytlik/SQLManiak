SELECT ORIGINAL_LOGIN() AS OriginalLogin,
       SUSER_SNAME() AS SecurityContext,
       CONNECTIONPROPERTY('auth_scheme') AS AuthScheme,
       CONNECTIONPROPERTY('net_transport') AS Transport,
       CONNECTIONPROPERTY('local_tcp_port') AS LocalPort;
