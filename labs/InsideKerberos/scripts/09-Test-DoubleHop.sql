-- Execute from remote SSMS on A as ordinary KerberosLabUser.
-- Set expected result manually for each phase. A failed remote query is not proof of missing KCD.
DECLARE @ExpectSuccess bit=0;
IF ORIGINAL_LOGIN() <> N'FIRMA\KerberosLabUser' THROW 51020,'Unexpected local login.',1;
IF CONVERT(nvarchar(40),CONNECTIONPROPERTY('auth_scheme')) <> N'KERBEROS'
    THROW 51021,'First hop not Kerberos.',1;
DECLARE @r table(LoginName nvarchar(128),AuthScheme nvarchar(40),ProbeId int);
BEGIN TRY
    INSERT @r
    SELECT LoginName,AuthScheme,ProbeId
    FROM OPENQUERY([KERBEROS_LAB_B],
      'SELECT CONVERT(nvarchar(128),ORIGINAL_LOGIN()) AS LoginName,
              CONVERT(nvarchar(40),CONNECTIONPROPERTY(''auth_scheme'')) AS AuthScheme,
              Id AS ProbeId FROM KerberosLab.dbo.Probe WHERE Id=1');
END TRY
BEGIN CATCH
    SELECT ERROR_NUMBER() AS ErrorNumber, ERROR_MESSAGE() AS ErrorMessage;
    IF @ExpectSuccess=1 THROW;
    SELECT 'OBSERVED: remote failure; verify cause in SQL B and KDC logs' AS Result;
    RETURN;
END CATCH;
SELECT * FROM @r;
IF @ExpectSuccess=0 THROW 51022,'Unexpected success: inspect mapping/delegation/cache.',1;
IF NOT EXISTS(SELECT 1 FROM @r WHERE LoginName=N'FIRMA\KerberosLabUser' AND AuthScheme=N'KERBEROS' AND ProbeId=1)
    THROW 51023,'Wrong remote identity, protocol or row.',1;
SELECT 'PASS: delegated identity, Kerberos and probe row' AS Result;
