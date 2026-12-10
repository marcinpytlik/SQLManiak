USE SQLManiakTriggerMonitoring;
GO
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET IMPLICIT_TRANSACTIONS OFF;
IF @@TRANCOUNT<>0 THROW 51230,'Independent connection required.',1;
IF TRY_CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<>16 OR DB_ID(N'TriggerMonitoringLab') IS NULL THROW 51231,'SQL 2022 LAB required.',1;
IF NOT EXISTS(SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND compatibility_level=160 AND state=0 AND is_read_only=0) THROW 51232,'Invalid repository.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @lock int;
 EXEC @lock=sys.sp_getapplock @Resource=N'SQLManiakTriggerMonitoring:migration',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=10000;
 IF @lock<0 THROW 51233,'Migration lock unavailable.',1;
 IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=1 AND MigrationName=N'Repository foundation') OR EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion NOT IN(1,2))
  THROW 51234,'Unexpected migration history.',1;
 IF EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=2)
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM monitoring.SchemaVersion WHERE MigrationVersion=2 AND MigrationName=N'Monitoring configuration and object identity')
    OR OBJECT_ID(N'monitoring.Source',N'U') IS NULL OR OBJECT_ID(N'monitoring.MonitoredTrigger',N'U') IS NULL OR OBJECT_ID(N'monitoring.ObjectGeneration',N'U') IS NULL
    OR NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'monitoring.ObjectGeneration') AND name=N'UX_ObjectGeneration_Open' AND is_unique=1 AND has_filter=1 AND is_disabled=0)
    OR OBJECT_ID(N'monitoring.ResolveTrigger',N'P') IS NULL OR OBJECT_ID(N'monitoring.RegisterTrigger',N'P') IS NULL OR OBJECT_ID(N'monitoring.ValidateTrigger',N'P') IS NULL
    THROW 51235,'Migration 0002 drift detected.',1;
 END
 ELSE
 BEGIN
 EXEC(N'CREATE TABLE monitoring.Source
(
 SourceId bigint IDENTITY PRIMARY KEY,
 SourceName sysname NOT NULL UNIQUE,
 InstanceName sysname NOT NULL,
 IsEnabled bit NOT NULL DEFAULT 1,
 CreatedUTC datetime2(7) NOT NULL DEFAULT SYSUTCDATETIME(),
 CHECK(LEN(SourceName)>0 AND LEN(InstanceName)>0)
);
CREATE TABLE monitoring.MonitoredTrigger
(
 TriggerId bigint IDENTITY PRIMARY KEY,
 SourceId bigint NOT NULL REFERENCES monitoring.Source(SourceId),
 DatabaseName sysname COLLATE Latin1_General_100_BIN2 NOT NULL,
 SchemaName sysname COLLATE Latin1_General_100_BIN2 NOT NULL,
 TableName sysname COLLATE Latin1_General_100_BIN2 NOT NULL,
 TriggerName sysname COLLATE Latin1_General_100_BIN2 NOT NULL,
 AlertThresholdMinutes int NOT NULL DEFAULT 60 CHECK(AlertThresholdMinutes BETWEEN 1 AND 10080),
 PollingIntervalSeconds int NOT NULL DEFAULT 60 CHECK(PollingIntervalSeconds BETWEEN 1 AND 3600),
 MetadataLockTimeoutMs int NOT NULL DEFAULT 3000 CHECK(MetadataLockTimeoutMs BETWEEN 1 AND 60000),
 IsEnabled bit NOT NULL DEFAULT 1,
 RecoveryAlertEnabled bit NOT NULL DEFAULT 1,
 CreatedUTC datetime2(7) NOT NULL DEFAULT SYSUTCDATETIME(),
 CONSTRAINT UQ_MonitoredTrigger_Name UNIQUE NONCLUSTERED(SourceId,DatabaseName,SchemaName,TableName,TriggerName),
 CHECK(LEN(DatabaseName)>0 AND LEN(SchemaName)>0 AND LEN(TableName)>0 AND LEN(TriggerName)>0)
);
CREATE TABLE monitoring.ObjectGeneration
(
 GenerationId bigint IDENTITY PRIMARY KEY,
 TriggerId bigint NOT NULL REFERENCES monitoring.MonitoredTrigger(TriggerId),
 DatabaseId int NOT NULL CHECK(DatabaseId>0),
 DatabaseGuid uniqueidentifier NOT NULL,
 ObjectId int NOT NULL CHECK(ObjectId>0),
 ParentId int NOT NULL CHECK(ParentId>0),
 ObjectCreateDate datetime NOT NULL,
 FirstSeenUTC datetime2(7) NOT NULL DEFAULT SYSUTCDATETIME(),
 LastSeenUTC datetime2(7) NOT NULL DEFAULT SYSUTCDATETIME(),
 ClosedUTC datetime2(7) NULL,
 CHECK(LastSeenUTC>=FirstSeenUTC AND (ClosedUTC IS NULL OR ClosedUTC>=LastSeenUTC))
);
CREATE UNIQUE INDEX UX_ObjectGeneration_Open ON monitoring.ObjectGeneration(TriggerId) WHERE ClosedUTC IS NULL;');
 EXEC(N'CREATE PROCEDURE monitoring.ResolveTrigger
 @DatabaseName sysname,@SchemaName sysname,@TableName sysname,@TriggerName sysname,
 @DatabaseId int OUTPUT,@DatabaseGuid uniqueidentifier OUTPUT,@ObjectId int OUTPUT,
 @ParentId int OUTPUT,@ObjectCreateDate datetime OUTPUT,@IsDisabled bit OUTPUT,
 @CanonicalSchema sysname OUTPUT,@CanonicalTable sysname OUTPUT,@CanonicalTrigger sysname OUTPUT
AS
BEGIN
 SET NOCOUNT ON;
 SELECT @DatabaseId=NULL,@DatabaseGuid=NULL,@ObjectId=NULL,@ParentId=NULL,@ObjectCreateDate=NULL,
 @IsDisabled=NULL,@CanonicalSchema=NULL,@CanonicalTable=NULL,@CanonicalTrigger=NULL;
 SELECT @DatabaseId=database_id FROM sys.databases WHERE name=@DatabaseName COLLATE DATABASE_DEFAULT AND state=0;
 IF @DatabaseId IS NULL OR ISNULL(HAS_DBACCESS(@DatabaseName),0)<>1
   THROW 51201,''Database unavailable or invisible.'',1;
 SELECT @DatabaseGuid=database_guid FROM sys.database_recovery_status WHERE database_id=@DatabaseId;
 IF @DatabaseGuid IS NULL THROW 51202,''Database identity unavailable.'',1;
 DECLARE @sql nvarchar(max)=N''USE ''+QUOTENAME(@DatabaseName)+N'';
 IF ISNULL(HAS_PERMS_BY_NAME(DB_NAME(),''''DATABASE'''',''''VIEW DEFINITION''''),0)<>1
   THROW 51203,''''Database VIEW DEFINITION required for reliable absence detection.'''',1;
 SELECT @o=t.object_id,@p=t.parent_id,@c=t.create_date,@d=t.is_disabled,
 @cs=s.name,@ct=b.name,@cg=t.name
 FROM sys.triggers t JOIN sys.tables b ON b.object_id=t.parent_id
 JOIN sys.schemas s ON s.schema_id=b.schema_id
 WHERE t.parent_class=1 AND t.is_ms_shipped=0 AND s.name=@s COLLATE DATABASE_DEFAULT
 AND b.name=@b COLLATE DATABASE_DEFAULT AND t.name=@g COLLATE DATABASE_DEFAULT;'';
 EXEC sys.sp_executesql @sql,N''@s sysname,@b sysname,@g sysname,@o int OUTPUT,@p int OUTPUT,@c datetime OUTPUT,@d bit OUTPUT,@cs sysname OUTPUT,@ct sysname OUTPUT,@cg sysname OUTPUT'',
 @SchemaName,@TableName,@TriggerName,@ObjectId OUTPUT,@ParentId OUTPUT,@ObjectCreateDate OUTPUT,@IsDisabled OUTPUT,@CanonicalSchema OUTPUT,@CanonicalTable OUTPUT,@CanonicalTrigger OUTPUT;
 IF DB_ID(@DatabaseName)<>@DatabaseId OR NOT EXISTS(SELECT 1 FROM sys.database_recovery_status WHERE database_id=@DatabaseId AND database_guid=@DatabaseGuid)
   THROW 51204,''Database identity changed during observation.'',1;
END;');
 EXEC(N'CREATE PROCEDURE monitoring.RegisterTrigger
 @SourceName sysname,@DatabaseName sysname,@SchemaName sysname,@TableName sysname,@TriggerName sysname,
 @TriggerId bigint OUTPUT
AS
BEGIN
 SET NOCOUNT ON;
 SET ANSI_PADDING ON;
 SET ANSI_WARNINGS ON;
 SET ARITHABORT ON;
 SET CONCAT_NULL_YIELDS_NULL ON;
 SET NUMERIC_ROUNDABORT OFF;
 SET XACT_ABORT ON;
 SET @TriggerId=NULL;
 IF @@TRANCOUNT<>0 THROW 51210,''Use independent autocommit connection.'',1;
 IF NULLIF(LTRIM(RTRIM(@SourceName)),N'''') IS NULL THROW 51211,''Source name required.'',1;
 SET LOCK_TIMEOUT 3000;
 BEGIN TRY
  BEGIN TRANSACTION;
  DECLARE @lock int;
  EXEC @lock=sys.sp_getapplock @Resource=N''SQLManiakTriggerMonitoring:registration'',@LockMode=N''Exclusive'',@LockOwner=N''Transaction'',@LockTimeout=3000;
  IF @lock<0 THROW 51212,''Registration lock unavailable.'',1;
  DECLARE @db int,@guid uniqueidentifier,@obj int,@par int,@created datetime,@disabled bit,
   @cs sysname,@ct sysname,@cg sysname,@source bigint,@now datetime2(7),@instance sysname=CONVERT(sysname,SERVERPROPERTY(''ServerName''));
  EXEC monitoring.ResolveTrigger @DatabaseName,@SchemaName,@TableName,@TriggerName,@db OUTPUT,@guid OUTPUT,@obj OUTPUT,@par OUTPUT,@created OUTPUT,@disabled OUTPUT,@cs OUTPUT,@ct OUTPUT,@cg OUTPUT;
  IF @obj IS NULL THROW 51213,''Trigger not found.'',1;
  SELECT @DatabaseName=name FROM sys.databases WHERE database_id=@db;
  SELECT @source=SourceId FROM monitoring.Source WHERE SourceName=@SourceName AND InstanceName=@instance AND IsEnabled=1;
  IF @source IS NULL
  BEGIN
   IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceName=@SourceName OR InstanceName=@instance)
     THROW 51214,''Source alias already bound or disabled.'',1;
   INSERT monitoring.Source(SourceName,InstanceName) VALUES(@SourceName,@instance);
   SET @source=SCOPE_IDENTITY();
  END;
  SELECT @TriggerId=TriggerId FROM monitoring.MonitoredTrigger WHERE SourceId=@source AND DatabaseName=@DatabaseName AND SchemaName=@cs AND TableName=@ct AND TriggerName=@cg;
  IF @TriggerId IS NULL
  BEGIN
   INSERT monitoring.MonitoredTrigger(SourceId,DatabaseName,SchemaName,TableName,TriggerName) VALUES(@source,@DatabaseName,@cs,@ct,@cg);
   SET @TriggerId=SCOPE_IDENTITY();
  END;
  SET @now=SYSUTCDATETIME();
  IF EXISTS(SELECT 1 FROM monitoring.ObjectGeneration WHERE TriggerId=@TriggerId AND ClosedUTC IS NULL AND LastSeenUTC>@now)
    THROW 51215,''Clock moved backwards.'',1;
  IF NOT EXISTS(SELECT 1 FROM monitoring.ObjectGeneration WHERE TriggerId=@TriggerId AND ClosedUTC IS NULL AND DatabaseId=@db AND DatabaseGuid=@guid AND ObjectId=@obj AND ParentId=@par AND ObjectCreateDate=@created)
  BEGIN
   UPDATE monitoring.ObjectGeneration SET ClosedUTC=@now WHERE TriggerId=@TriggerId AND ClosedUTC IS NULL;
   INSERT monitoring.ObjectGeneration(TriggerId,DatabaseId,DatabaseGuid,ObjectId,ParentId,ObjectCreateDate,FirstSeenUTC,LastSeenUTC)
   VALUES(@TriggerId,@db,@guid,@obj,@par,@created,@now,@now);
  END
  ELSE UPDATE monitoring.ObjectGeneration SET LastSeenUTC=@now WHERE TriggerId=@TriggerId AND ClosedUTC IS NULL;
  COMMIT;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  SET @TriggerId=NULL;
  THROW;
 END CATCH;
END;');
 EXEC(N'CREATE PROCEDURE monitoring.ValidateTrigger @TriggerId bigint,
 @ObservedState varchar(20)=NULL OUTPUT,@IdentityStatus varchar(20)=NULL OUTPUT,
 @ErrorNumber int=NULL OUTPUT,@EmitResult bit=1
AS
BEGIN
 SET NOCOUNT ON;
 DECLARE @database sysname,@schema sysname,@table sysname,@trigger sysname,@timeout int,
 @db int,@guid uniqueidentifier,@obj int,@par int,@created datetime,@disabled bit,@cs sysname,@ct sysname,@cg sysname,
 @generation bigint,@expectedDb int,@expectedGuid uniqueidentifier,@expectedObj int,@expectedPar int,@expectedCreated datetime,
 @state varchar(20)=''UNKNOWN'',@identity varchar(20)=''UNKNOWN'',@error int=NULL,@message nvarchar(2048)=NULL;
 SELECT @database=m.DatabaseName,@schema=m.SchemaName,@table=m.TableName,@trigger=m.TriggerName,@timeout=m.MetadataLockTimeoutMs,
 @generation=g.GenerationId,@expectedDb=g.DatabaseId,@expectedGuid=g.DatabaseGuid,@expectedObj=g.ObjectId,@expectedPar=g.ParentId,@expectedCreated=g.ObjectCreateDate
 FROM monitoring.MonitoredTrigger m JOIN monitoring.Source s ON s.SourceId=m.SourceId
 LEFT JOIN monitoring.ObjectGeneration g ON g.TriggerId=m.TriggerId AND g.ClosedUTC IS NULL
 WHERE m.TriggerId=@TriggerId AND m.IsEnabled=1 AND s.IsEnabled=1 AND s.InstanceName=CONVERT(sysname,SERVERPROPERTY(''ServerName''));
 IF @database IS NULL THROW 51220,''Unknown, disabled or nonlocal configuration.'',1;
 IF @@TRANCOUNT<>0 THROW 51221,''Use independent autocommit connection.'',1;
 IF @timeout NOT BETWEEN 1 AND 60000 THROW 51222,''Invalid metadata lock timeout.'',1;
 BEGIN TRY
  -- SET and metadata read must execute in the same dynamic scope.
  DECLARE @resolveSql nvarchar(max)=N''SET LOCK_TIMEOUT ''+CONVERT(nvarchar(12),@timeout)+N'';
  EXEC monitoring.ResolveTrigger @database,@schema,@table,@trigger,@db OUTPUT,@guid OUTPUT,@obj OUTPUT,@par OUTPUT,@created OUTPUT,@disabled OUTPUT,@cs OUTPUT,@ct OUTPUT,@cg OUTPUT;'';
  EXEC sys.sp_executesql @resolveSql,
    N''@database sysname,@schema sysname,@table sysname,@trigger sysname,@db int OUTPUT,@guid uniqueidentifier OUTPUT,@obj int OUTPUT,@par int OUTPUT,@created datetime OUTPUT,@disabled bit OUTPUT,@cs sysname OUTPUT,@ct sysname OUTPUT,@cg sysname OUTPUT'',
    @database,@schema,@table,@trigger,@db OUTPUT,@guid OUTPUT,@obj OUTPUT,@par OUTPUT,@created OUTPUT,@disabled OUTPUT,@cs OUTPUT,@ct OUTPUT,@cg OUTPUT;
  IF @obj IS NULL SELECT @state=''MISSING'',@identity=''MISSING'';
  ELSE IF @generation IS NULL OR @db<>@expectedDb OR @guid<>@expectedGuid OR @obj<>@expectedObj OR @par<>@expectedPar OR @created<>@expectedCreated
   SELECT @state=''UNKNOWN'',@identity=''CHANGED'';
  ELSE SELECT @state=CASE WHEN @disabled=1 THEN ''DISABLED'' ELSE ''ENABLED'' END,@identity=''MATCH'';
 END TRY
 BEGIN CATCH
  SELECT @error=ERROR_NUMBER(),@message=ERROR_MESSAGE(),@state=''UNKNOWN'',@identity=''UNKNOWN'';
 END CATCH;
 SELECT @ObservedState=@state,@IdentityStatus=@identity,@ErrorNumber=@error;
 IF @EmitResult=1 SELECT @TriggerId TriggerId,@generation GenerationId,@state ObservedState,@identity IdentityStatus,@db DatabaseId,@guid DatabaseGuid,@obj ObjectId,@par ParentId,@created ObjectCreateDate,@disabled IsDisabled,SYSUTCDATETIME() ObservationUTC,@error ErrorNumber,@message ErrorMessage;
END;');
 INSERT monitoring.SchemaVersion(MigrationVersion,MigrationName) VALUES(2,N'Monitoring configuration and object identity');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
SELECT * FROM monitoring.SchemaVersion ORDER BY MigrationVersion;
GO
