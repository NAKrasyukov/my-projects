SELECT 
    session_id, 
    command, 
    status, 
    percent_complete, 
    estimated_completion_time / 1000 / 60 AS minutes_left,
    wait_type
FROM sys.dm_exec_requests 
WHERE command LIKE 'RESTORE%' OR command = 'RECOVERY';


RESTORE DATABASE [test] WITH RECOVERY;