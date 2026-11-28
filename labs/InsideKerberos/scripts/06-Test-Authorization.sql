-- Run as FIRMA\KerberosLabUser in KerberosLab on A or B.
SET NOCOUNT ON;
IF DB_NAME() <> N'KerberosLab' THROW 51002,'Connect to KerberosLab first.',1;
IF IS_SRVROLEMEMBER('sysadmin') = 1 OR IS_MEMBER('db_owner') = 1
    THROW 51003,'Use an ordinary lab account.',1;
IF CONVERT(nvarchar(40),CONNECTIONPROPERTY('auth_scheme')) <> N'KERBEROS'
    THROW 51004,'Expected Kerberos authentication.',1;
IF ORIGINAL_LOGIN() <> N'FIRMA\KerberosLabUser' THROW 51005,'Unexpected login.',1;
IF NOT EXISTS(SELECT 1 FROM dbo.Probe WHERE Id=1) THROW 51006,'Expected probe row missing.',1;
SELECT 'PASS: SELECT' AS Result;
BEGIN TRY
    BEGIN TRAN;
    INSERT dbo.Probe VALUES(2);
    ROLLBACK;
    THROW 51007,'FAIL: INSERT unexpectedly permitted.',1;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    IF ERROR_NUMBER() <> 229 THROW;
    SELECT 'PASS: INSERT denied' AS Result, ERROR_NUMBER() AS ErrorNumber;
END CATCH;
