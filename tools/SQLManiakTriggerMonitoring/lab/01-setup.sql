USE master;
GO
IF DB_ID(N'TriggerMonitoringLab') IS NULL CREATE DATABASE TriggerMonitoringLab;
GO
USE TriggerMonitoringLab;
GO
IF OBJECT_ID(N'dbo.Orders',N'U') IS NULL CREATE TABLE dbo.Orders(Id int PRIMARY KEY);
GO
CREATE OR ALTER TRIGGER dbo.trg_Orders ON dbo.Orders AFTER INSERT AS
BEGIN
 SET NOCOUNT ON;
END;
GO
CREATE OR ALTER PROCEDURE dbo.DisableOrdersTrigger AS
BEGIN
 DISABLE TRIGGER dbo.trg_Orders ON dbo.Orders;
END;
GO
SELECT @@VERSION AS EngineVersion;
SELECT name,is_disabled FROM sys.triggers WHERE parent_id=OBJECT_ID(N'dbo.Orders');
