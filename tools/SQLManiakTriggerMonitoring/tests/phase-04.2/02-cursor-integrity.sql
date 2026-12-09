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
SET IMPLICIT_TRANSACTIONS OFF;
SET XACT_ABORT OFF;
DECLARE @s bigint,@s2 bigint,@g uniqueidentifier=NEWID(),@g2 uniqueidentifier=NEWID(),@g3 uniqueidentifier=NEWID(),@b bigint,@path nvarchar(260),@file nvarchar(260),@offset bigint,@block bigint,@rv binary(8),@err int=0,@suffix nvarchar(36)=CONVERT(nvarchar(36),NEWID());
BEGIN TRY
 BEGIN TRANSACTION;
 INSERT monitoring.Source(SourceName,InstanceName) VALUES(N'CursorA-'+@suffix,N'SyntheticOnly');SET @s=SCOPE_IDENTITY();
 INSERT monitoring.Source(SourceName,InstanceName) VALUES(N'CursorB-'+@suffix,N'SyntheticOnly');SET @s2=SCOPE_IDENTITY();
 INSERT monitoring.XeStream(SourceId,StreamGeneration,SessionName,XelPath) VALUES(@s,@g,N'Probe',N'/lab/a*.xel'),(@s2,@g2,N'Probe',N'/lab/a*.xel');
 INSERT monitoring.XeImportedBlock(SourceId,StreamGeneration,FileName,FileOffset,EventCount) VALUES(@s,@g,N'/lab/a_0_1.xel',4096,1);SET @b=SCOPE_IDENTITY();
 INSERT monitoring.XeRawEvent(BlockId,EventTimestampUTC,EventName,EventData) VALUES(@b,SYSUTCDATETIME(),N'probe',N'<event/>');
 BEGIN TRY
  EXEC monitoring.ResolveXeCursor @s,@g,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@block OUTPUT,@rv OUTPUT;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>52022 OR XACT_STATE()<>1 THROW 52034,'Blocks without checkpoint not rejected.',1;
 SELECT 'CP09_INVALID_CHECKPOINT PASS' TestName;
 INSERT monitoring.XeCheckpoint(SourceId,StreamGeneration,LastImportedBlockId) VALUES(@s,@g,@b);
 EXEC monitoring.ResolveXeCursor @s,@g,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@block OUTPUT,@rv OUTPUT;
 IF ISNULL(@path,N'')<>N'/lab/a*.xel' OR ISNULL(@file,N'')<>N'/lab/a_0_1.xel' OR ISNULL(@offset,-1)<>4096 OR ISNULL(@block,-1)<>@b OR @rv IS NULL THROW 52035,'Cursor resolution failed.',1;
 SELECT 'CP04_CHECKPOINT_RESOLUTION PASS' TestName,@file InitialFile,@offset InitialOffset;
 SET @err=0;
 BEGIN TRY
  EXEC monitoring.ResolveXeCursor @s2,@g,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@block OUTPUT,@rv OUTPUT;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 -- OUTPUT copy-back is not guaranteed when EXEC terminates with THROW.
 -- Only successful EXEC results are consumable; reject by error number and transaction state.
 SELECT 'CP07_REJECTION_DIAGNOSTICS' TestName,@err ErrorNumber,XACT_STATE() TransactionState,@path CallerPathAfterError;
 IF @err<>52020 OR XACT_STATE()<>1 THROW 52036,'Cross-source rejection or transaction state incorrect.',1;
 -- Discard all outputs from failed EXEC explicitly.
 SELECT @path=NULL,@file=NULL,@offset=NULL,@block=NULL,@rv=NULL;
 EXEC monitoring.ResolveXeCursor @s2,@g2,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@block OUTPUT,@rv OUTPUT;
 IF ISNULL(@path,N'')<>N'/lab/a*.xel' OR @file IS NOT NULL OR @offset IS NOT NULL OR @block IS NOT NULL OR @rv IS NOT NULL THROW 52042,'Valid second source inherited first source cursor.',1;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.XeImportedBlock(SourceId,StreamGeneration,FileName,FileOffset,EventCount) VALUES(@s2,@g,N'/lab/a_0_1.xel',4096,1);
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 52037,'Unregistered stream block accepted.',1;
 SELECT 'CP07_SOURCE_ISOLATION PASS' TestName;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.XeStream(SourceId,StreamGeneration,SessionName,XelPath) VALUES(@s,@g3,N'Probe',N'/lab/a*.xel');
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err NOT IN(2601,2627) OR XACT_STATE()<>1 THROW 52038,'Multiple active generations accepted.',1;
 -- Simulated administrative transition, not exposed by registration API.
 UPDATE monitoring.XeStream SET ClosedUTC=SYSUTCDATETIME(),CloseReason=N'Synthetic transition' WHERE SourceId=@s AND StreamGeneration=@g;
 INSERT monitoring.XeStream(SourceId,StreamGeneration,SessionName,XelPath) VALUES(@s,@g3,N'Probe',N'/lab/a*.xel');
 EXEC monitoring.ResolveXeCursor @s,@g3,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@block OUTPUT,@rv OUTPUT;
 IF @path IS NULL OR @file IS NOT NULL OR @offset IS NOT NULL OR @block IS NOT NULL OR @rv IS NOT NULL THROW 52039,'Old checkpoint leaked into new generation.',1;
 SET @err=0;
 BEGIN TRY
  EXEC monitoring.ResolveXeCursor @s,@g,@path OUTPUT,@file OUTPUT,@offset OUTPUT,@block OUTPUT,@rv OUTPUT;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 SELECT 'CP08_REJECTION_DIAGNOSTICS' TestName,@err ErrorNumber,XACT_STATE() TransactionState;
 IF @err<>52020 OR XACT_STATE()<>1 THROW 52040,'Closed stream rejection or transaction state incorrect.',1;
 SELECT @path=NULL,@file=NULL,@offset=NULL,@block=NULL,@rv=NULL;
 SELECT 'CP08_GENERATION_ISOLATION PASS' TestName;
 ROLLBACK;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId IN(@s,@s2)) OR EXISTS(SELECT 1 FROM monitoring.XeStream WHERE SourceId IN(@s,@s2)) OR EXISTS(SELECT 1 FROM monitoring.XeImportedBlock WHERE BlockId=@b) OR EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId IN(@s,@s2)) OR EXISTS(SELECT 1 FROM monitoring.XeRawEvent WHERE BlockId=@b) THROW 52041,'Synthetic rows persisted.',1;
SELECT 'CP10_REPOSITORY_INTEGRITY PASS' TestName;
GO
