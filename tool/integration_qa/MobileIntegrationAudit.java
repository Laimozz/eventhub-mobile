import java.nio.file.*;
import java.sql.*;
import java.util.*;
import org.flywaydb.core.Flyway;
public class MobileIntegrationAudit {
 public static void main(String[] args)throws Exception {
  var root=Path.of("D:/Phuc/Do_an");var out=root.resolve("eventhub-mobile/build/integration-qa");var p=new Properties();
  try(var r=Files.newBufferedReader(root.resolve("eventhub-backend/application-local.properties"))){p.load(r);}
  String url="jdbc:postgresql://127.0.0.1:5432/eventhub_fresh_test?options=-c%20default_transaction_read_only=on";
  var flyway=Flyway.configure().dataSource(url,p.getProperty("spring.datasource.username"),p.getProperty("spring.datasource.password"))
   .locations("filesystem:D:/Phuc/Do_an/eventhub-backend/src/main/resources/db/migration").cleanDisabled(true).load();
  flyway.validate(); if(flyway.info().pending().length!=0)throw new IllegalStateException("Pending migration");
  var snapshot=new Properties();
  try(var db=DriverManager.getConnection(url,p.getProperty("spring.datasource.username"),p.getProperty("spring.datasource.password"))) {
   db.setReadOnly(true);db.setAutoCommit(false);db.setTransactionIsolation(Connection.TRANSACTION_REPEATABLE_READ);
   try(var s=db.createStatement();var r=s.executeQuery("SELECT current_database(),current_setting('transaction_read_only')")){r.next();if(!r.getString(1).equals("eventhub_fresh_test")||!r.getString(2).equals("on"))throw new IllegalStateException();}
   var tables=new ArrayList<String>();try(var s=db.createStatement();var r=s.executeQuery("SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename")){while(r.next())tables.add(r.getString(1));}
   for(String t:tables){if(!t.matches("[a-z_0-9]+"))throw new IllegalStateException();try(var s=db.createStatement();var r=s.executeQuery("SELECT count(*), md5(coalesce(string_agg(row_to_json(x)::text, E'\\n' ORDER BY row_to_json(x)::text),'')) FROM public.\""+t+"\" x")){r.next();snapshot.setProperty(t,r.getLong(1)+":"+r.getString(2));}}
   try(var s=db.createStatement();var r=s.executeQuery("SELECT status,checked_in_at,checked_in_by FROM tickets WHERE id=1")){r.next();snapshot.setProperty("ticket1",r.getString(1)+"|"+r.getString(2)+"|"+r.getString(3));}
   try(var s=db.createStatement();var r=s.executeQuery("SELECT start_time,end_time FROM events WHERE id=2")){if(!r.next())throw new IllegalStateException("Event2 missing");snapshot.setProperty("event2.start",r.getObject(1,java.time.LocalDateTime.class).toString());snapshot.setProperty("event2.end",r.getObject(2,java.time.LocalDateTime.class).toString());System.out.println("EVENT2_UTC start="+snapshot.getProperty("event2.start")+" end="+snapshot.getProperty("event2.end"));}
   try(var s=db.createStatement();var r=s.executeQuery("SELECT count(*),max(version::int),bool_and(success) FROM flyway_schema_history WHERE version IS NOT NULL")){r.next();if(r.getInt(1)!=17||r.getInt(2)!=17||!r.getBoolean(3))throw new IllegalStateException("Expected V1-V17");}
   db.rollback();
  }
  try(var w=Files.newBufferedWriter(out.resolve(args[0]+"-db.properties"))){snapshot.store(w,"Read-only fingerprints; no raw business records");}
  if(!args[0].equals("before")) {
   var before=new Properties();try(var r=Files.newBufferedReader(out.resolve("before-db.properties"))){before.load(r);}
   for(String t:before.stringPropertyNames())if(!before.getProperty(t).equals(snapshot.getProperty(t))){
    System.out.println("CHANGED "+t+" before="+before.getProperty(t).split(":")[0]+" after="+snapshot.getProperty(t).split(":")[0]);
    if(!t.equals("refresh_tokens"))throw new IllegalStateException("Protected data changed: "+t);
   }
   System.out.println("PROTECTED_BUSINESS_DATA_UNCHANGED ticket1="+snapshot.getProperty("ticket1"));
  }
  System.out.println("FLYWAY_VALIDATED pending=0 datasource=eventhub_fresh_test readOnly=true tables="+snapshot.size());
 }
}