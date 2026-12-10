-- Synthetic data only. Everything written here is rolled back.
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
IF @@TRANCOUNT<>0 THROW 51420,'Independent test session required.',1;
IF (SELECT COUNT(*) FROM monitoring.SchemaVersion)<>3 THROW 51421,'Unexpected ledger.',1;
DECLARE @s bigint,@s2 bigint,@b bigint,@b2 bigint,@b3 bigint,@b4 bigint,
 @g uniqueidentifier=NEWID(),@g2 uniqueidentifier=NEWID(),@suffix nvarchar(36)=CONVERT(nvarchar(36),NEWID()),
 @utc datetime2(7)=SYSUTCDATETIME(),@payload nvarchar(max),@i int=0,@err int,
 @file nvarchar(260)=N'/lab/synthetic_001.xel';
SET @payload=N'<event name="sql_statement_completed"><data name="statement"><value>'+REPLICATE(CONVERT(nvarchar(max),N'X'),12000)+N'</value></data></event>';
BEGIN TRY
 BEGIN TRANSACTION;
 INSERT monitoring.Source(SourceName,InstanceName) VALUES(N'XeTestA-'+@suffix,N'SyntheticOnly');
 SET @s=SCOPE_IDENTITY();
 INSERT monitoring.Source(SourceName,InstanceName) VALUES(N'XeTestB-'+@suffix,N'SyntheticOnly');
 SET @s2=SCOPE_IDENTITY();
 INSERT monitoring.XeImportedBlock(SourceId,StreamGeneration,FileName,FileOffset,EventCount) VALUES(@s,@g,@file,114688,61);
 SET @b=SCOPE_IDENTITY();
 WHILE @i<61
 BEGIN
  INSERT monitoring.XeRawEvent(BlockId,EventTimestampUTC,EventName,EventData) VALUES(@b,@utc,N'sql_statement_completed',@payload);
  SET @i+=1;
 END;
 IF (SELECT COUNT_BIG(*) FROM monitoring.XeRawEvent WHERE BlockId=@b)<>61
 OR (SELECT COUNT(DISTINCT EventHash) FROM monitoring.XeRawEvent WHERE BlockId=@b)<>1
 OR EXISTS(SELECT 1 FROM monitoring.XeRawEvent WHERE BlockId=@b AND (DATALENGTH(EventData)<>DATALENGTH(@payload) OR EventHash<>HASHBYTES('SHA2_256',@payload) OR CONVERT(varbinary(max),EventData)<>CONVERT(varbinary(max),@payload)))
  THROW 51422,'Event multiplicity or payload integrity failed.',1;
 SELECT N'MULTIPLICITY_AND_PAYLOAD' TestName,N'PASS' Result,61 Events,DATALENGTH(@payload) PayloadBytes;
 INSERT monitoring.XeCheckpoint(SourceId,StreamGeneration,LastImportedBlockId) VALUES(@s,@g,@b);
 -- Same physical location in another stream or source is distinct.
 INSERT monitoring.XeImportedBlock(SourceId,StreamGeneration,FileName,FileOffset,EventCount) VALUES(@s,@g2,@file,114688,1);
 SET @b2=SCOPE_IDENTITY();
 INSERT monitoring.XeImportedBlock(SourceId,StreamGeneration,FileName,FileOffset,EventCount) VALUES(@s2,@g,@file,114688,1);
 SET @b3=SCOPE_IDENTITY();
 SELECT N'SOURCE_STREAM_NAMESPACE' TestName,N'PASS' Result;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.XeImportedBlock(SourceId,StreamGeneration,FileName,FileOffset,EventCount) VALUES(@s,@g,@file,114688,1);
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err NOT IN(2601,2627) OR XACT_STATE()<>1 THROW 51423,'Duplicate block not rejected.',1;
 SELECT N'DUPLICATE_BLOCK_REJECTED' TestName,N'PASS' Result,@err ErrorNumber;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.XeCheckpoint SET LastImportedBlockId=@b2 WHERE SourceId=@s AND StreamGeneration=@g;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51424,'Cross-stream checkpoint accepted.',1;
 SET @err=0;
 BEGIN TRY
  UPDATE monitoring.XeCheckpoint SET LastImportedBlockId=@b3 WHERE SourceId=@s AND StreamGeneration=@g;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51425,'Cross-source checkpoint accepted.',1;
 SELECT N'CHECKPOINT_SCOPE' TestName,N'PASS' Result;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.XeRawEvent(BlockId,EventTimestampUTC,EventName,EventData) VALUES(-1,@utc,N'test',N'<event/>');
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51426,'Orphan raw event accepted.',1;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.XeImportedBlock(SourceId,StreamGeneration,FileName,FileOffset,EventCount) VALUES(@s,@g,@file,-1,1);
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51427,'Negative offset accepted.',1;
 SET @err=0;
 BEGIN TRY
  INSERT monitoring.XeImportedBlock(SourceId,StreamGeneration,FileName,FileOffset,EventCount) VALUES(@s,@g,@file,118784,0);
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51428,'Empty block accepted.',1;
 SET @err=0;
 BEGIN TRY
  DELETE monitoring.XeImportedBlock WHERE BlockId=@b;
 END TRY BEGIN CATCH SET @err=ERROR_NUMBER(); END CATCH;
 IF @err<>547 OR XACT_STATE()<>1 THROW 51429,'Referenced block deleted.',1;
 SELECT N'FK_AND_CHECK_CONSTRAINTS' TestName,N'PASS' Result;
 -- Demonstrate transactional rollback of a complete write set, not a real importer.
 SAVE TRANSACTION BlockProbe;
 INSERT monitoring.XeImportedBlock(SourceId,StreamGeneration,FileName,FileOffset,EventCount) VALUES(@s,@g,@file,118784,2);
 SET @b4=SCOPE_IDENTITY();
 INSERT monitoring.XeRawEvent(BlockId,EventTimestampUTC,EventName,EventData)
 VALUES(@b4,@utc,N'test',N'<event/>'),(@b4,@utc,N'test',N'<event/>');
 UPDATE monitoring.XeCheckpoint SET LastImportedBlockId=@b4,UpdatedUTC=SYSUTCDATETIME() WHERE SourceId=@s AND StreamGeneration=@g;
 IF NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@g AND LastImportedBlockId=@b4) THROW 51430,'Checkpoint advancement failed.',1;
 ROLLBACK TRANSACTION BlockProbe;
 IF EXISTS(SELECT 1 FROM monitoring.XeImportedBlock WHERE BlockId=@b4)
 OR EXISTS(SELECT 1 FROM monitoring.XeRawEvent WHERE BlockId=@b4)
 OR NOT EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId=@s AND StreamGeneration=@g AND LastImportedBlockId=@b)
 THROW 51431,'Atomic rollback failed.',1;
 SELECT N'ATOMIC_WRITE_ROLLBACK' TestName,N'PASS' Result;
 ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
IF EXISTS(SELECT 1 FROM monitoring.Source WHERE SourceId IN(@s,@s2))
 OR EXISTS(SELECT 1 FROM monitoring.XeImportedBlock WHERE SourceId IN(@s,@s2))
 OR EXISTS(SELECT 1 FROM monitoring.XeRawEvent WHERE BlockId IN(@b,@b2,@b3,@b4))
 OR EXISTS(SELECT 1 FROM monitoring.XeCheckpoint WHERE SourceId IN(@s,@s2))
 THROW 51432,'Synthetic data persisted.',1;
SELECT N'TEST_DATA_ROLLBACK' TestName,N'PASS' Result;
GO
