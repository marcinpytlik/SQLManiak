USE SQLManiakTriggerMonitoring;
GO
SET NOCOUNT ON;
SET XACT_ABORT OFF;
SET IMPLICIT_TRANSACTIONS OFF;
IF @@TRANCOUNT<>0 THROW 51110, 'Dedicated test session required.', 1;
DECLARE @Tests table(Id int PRIMARY KEY, VersionNumber int, Name nvarchar(200), ExpectedError int);
INSERT @Tests VALUES(1,1,N'Duplicate',2627),(2,0,N'Invalid version',547),(3,2,N'',547);
DECLARE @i int=1,@Version int,@Name nvarchar(200),@Expected int,@Actual int;
WHILE @i<=3
BEGIN
    SELECT @Version=VersionNumber,@Name=Name,@Expected=ExpectedError FROM @Tests WHERE Id=@i;
    SET @Actual=0;
    BEGIN TRANSACTION;
    BEGIN TRY
        INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(@Version,@Name);
    END TRY
    BEGIN CATCH
        SET @Actual=ERROR_NUMBER();
    END CATCH;
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    IF @Actual<>@Expected THROW 51111, 'Unexpected constraint test outcome.', 1;
    SELECT @i AS TestId,@Actual AS ErrorNumber,N'PASS' AS Result;
    SET @i+=1;
END;
BEGIN TRANSACTION;
INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(2,N'Rollback probe');
ROLLBACK TRANSACTION;
IF EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=2)
    THROW 51112, 'Rollback probe persisted.', 1;
SELECT N'ROLLBACK' AS TestName,N'PASS' AS Result;
GO
